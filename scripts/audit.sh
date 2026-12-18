#!/usr/bin/env bash
set -uo pipefail
cd "$(dirname "$0")/.."
unset REDIS_PASSWORD
rc=0
check() {
    local label=$1
    shift
    if "$@"; then echo "OK  $label"; else echo "FAIL  $label"; rc=1; fi
}
healthy() {
    local id
    id=$(docker compose ps -q redis) && [[ -n "$id" ]] &&
    [[ $(docker inspect -f '{{.State.Health.Status}}' "$id") == healthy ]]
}
local_port() {
    [[ $(docker compose port app 8001) == 127.0.0.1:8001 ]] &&
    [[ $(docker inspect -f '{{json .NetworkSettings.Ports}}' "$(docker compose ps -q app)") == '{"8001/tcp":[{"HostIp":"127.0.0.1","HostPort":"8001"}]}' ]]
}
echo '[6] Контрольная работа № 2'
check Redis healthy
check 127.0.0.1:8001 local_port
check .env test "$(stat -c %a .env)" = 600
check TLS openssl x509 -checkend 2592000 -noout -in /etc/ssl/certs/kr2.crt
check nginx test -L /etc/nginx/sites-enabled/kr2
exit "$rc"
