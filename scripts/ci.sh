#!/usr/bin/env bash
set -euo pipefail
[[ ${GITHUB_ACTIONS:-} == true && ${RUNNER_ENVIRONMENT:-} == github-hosted ]]
unset REDIS_PASSWORD
export COMPOSE_PROJECT_NAME=kr2
echo '=== runtime ==='
docker version --format '{{.Server.Version}}'
docker compose version
if ! command -v nginx >/dev/null; then
    sudo apt-get update -qq
    sudo apt-get install -y -qq nginx
fi
sudo systemctl start nginx
if command -v ufw >/dev/null; then sudo ufw status numbered > "$RUNNER_TEMP/ufw-before"; fi
bash scripts/secret.sh
echo "::add-mask::$(cut -d= -f2 .env)"
cp app.py "$RUNNER_TEMP/app.py"
sed -i '1d' app.py
docker build --progress=plain -t kr2-app:1.0 . > "$RUNNER_TEMP/build" 2>&1 || { tail -30 "$RUNNER_TEMP/build"; exit 1; }
echo '=== image ==='
docker run --rm kr2-app:1.0 id
docker inspect -f '{{json .Config.Cmd}}' kr2-app:1.0
docker run -d --rm --name kr2-test -p 127.0.0.1:8001:8001 kr2-app:1.0
curl -fsS --retry 8 --retry-all-errors --retry-delay 1 http://127.0.0.1:8001/health
time docker stop kr2-test
docker image ls kr2-app
mv "$RUNNER_TEMP/app.py" app.py
echo '=== rebuild ==='
docker build --progress=plain -t kr2-app:1.0 .
docker compose up -d --build --wait
echo '=== compose ==='
docker compose ps
base=http://127.0.0.1:8001
curl --retry 8 --retry-all-errors --retry-delay 1 -fsS "$base/health"
for i in 1 2 3; do curl -fsS "$base/" | tee "$RUNNER_TEMP/result"; grep -q "hits: $i$" "$RUNNER_TEMP/result"; done
docker compose top
for s in app redis; do
    id=$(docker compose ps -q "$s")
    uid=$(docker top "$id" -eo pid,uid | awk 'NR==2 {print $2}')
    echo "$s uid=$uid"
    [[ -n "$uid" && "$uid" != 0 ]]
done
test -z "$(docker run --rm --user root kr2-app:1.0 find / -xdev -name .env)"
echo 'find .env: empty'
docker compose exec -T app getent hosts redis
docker compose exec -T redis redis-cli ping | grep NOAUTH
docker compose port app 8001
docker compose port redis 6379 || true
test -z "$(docker compose ps -q redis | xargs docker port)"
sudo ss -tlnp | grep -E ':(8001|6379)\b' || true
echo '=== persistence ==='
docker compose down
docker volume ls | grep redis_data
docker compose up -d --wait
curl --retry 8 --retry-all-errors --retry-delay 1 -fsS "$base/health"
curl -fsS "$base/" | grep 'hits: 4$'
echo '=== TLS ==='
bash scripts/tls.sh
sleep 1
name=api.devops.local
crt=/etc/ssl/certs/kr2.crt
curl -sSI --resolve "$name:80:127.0.0.1" "http://$name/" | grep -Ei 'HTTP/|location:'
args=(--resolve "$name:443:127.0.0.1")
rc=0
curl -sSI "${args[@]}" "https://$name/" || rc=$?
echo "untrusted exit=$rc"
test "$rc" = 60
curl -fsS "${args[@]}" --cacert "$crt" "https://$name/"
curl -fsS "${args[@]}" --cacert "$crt" "https://$name/whoami"
openssl s_client -connect 127.0.0.1:443 -servername "$name" </dev/null 2>/dev/null | openssl x509 -noout -subject -ext subjectAltName
ip=$(hostname -I | awk '{print $1}')
if curl --noproxy '*' -fsS -m 3 "http://$ip:8001/health"; then exit 1; fi
echo '=== audit ==='
if [[ -f $RUNNER_TEMP/ufw-before ]]; then
    diff <(sudo ufw status numbered) "$RUNNER_TEMP/ufw-before" && echo 'UFW unchanged' || exit 1
fi
stat -c '%a %U %n' .env
sudo stat -c '%a %U %n' /etc/ssl/private/kr2.key
pw=$(cut -d= -f2 .env)
rc=0
grep -rlF --exclude=.env --exclude-dir=.git -- "$pw" . || rc=$?
test "$rc" = 1
unset pw
echo 'No password outside .env'
bash scripts/audit.sh
echo 'Simulated incorrect port mapping'
docker() {
    if [[ "$*" == "compose port app 8001" ]]; then echo 0.0.0.0:8001; else command docker "$@"; fi
}
export -f docker
rc=0
bash scripts/audit.sh || rc=$?
echo "negative exit=$rc"
test "$rc" = 1
unset -f docker
bash scripts/audit.sh
echo 'final exit=0'
