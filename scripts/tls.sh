#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
key=/etc/ssl/private/kr2.key
crt=/etc/ssl/certs/kr2.crt
site=/etc/nginx/sites-available/kr2
link=/etc/nginx/sites-enabled/kr2
if ! sudo test -e "$key" && ! sudo test -e "$crt"; then
    sudo openssl req -x509 -newkey rsa:3072 -sha256 -nodes -days 365 \
        -subj '/CN=api.devops.local' -addext 'subjectAltName=DNS:api.devops.local' \
        -keyout "$key" -out "$crt" 2>/dev/null
fi
sudo test -f "$key"
openssl x509 -in "$crt" -noout -checkhost api.devops.local | grep 'does match'
sudo chown root:root "$key"
sudo chmod 600 "$key"
if sudo test -e "$site"; then
    sudo cmp nginx/kr2 "$site" || { echo "Existing site differs"; exit 1; }
else
    sudo install -m 644 nginx/kr2 "$site"
fi
created=0
if ! sudo test -L "$link"; then
    sudo ln -s "$site" "$link"
    created=1
fi
[[ $(readlink -f "$link") == "$site" ]]
if ! sudo nginx -t; then
    if ((created)); then sudo unlink "$link"; fi
    exit 1
fi
sudo systemctl reload nginx
sudo stat -c '%a %U %n' "$key"
