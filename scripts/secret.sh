#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
umask 077
if [[ ! -e .env && ! -L .env ]]; then
    pw=$(openssl rand -hex 32)
    (set -C; printf 'REDIS_PASSWORD=%s\n' "$pw" > .env)
    unset pw
fi
[[ -f .env && ! -L .env && -O .env ]]
chmod 600 .env
grep -Eq '^REDIS_PASSWORD=[0-9a-fA-F]{32,}$' .env
stat -c '%a %U %n' .env
