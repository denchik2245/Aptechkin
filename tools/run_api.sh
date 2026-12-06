#!/bin/sh
# Development account server (server/) for local testing of sign-in.
# The pepper is generated once and kept in server/.data/ (not in Git), so
# sessions survive a restart. Codes are shown in the app only for
# addresses at example.test (APP_DEV_MAIL=1); real mail is not sent.
set -eu
cd "$(dirname "$0")/.."
# python3 on macOS; on Windows «python3» may be the Microsoft Store stub,
# so fall back to the «py -3» launcher.
if python3 -c "" >/dev/null 2>&1; then PY=python3; else PY="py -3"; fi
mkdir -p server/.data
if [ ! -s server/.data/pepper ]; then
  (umask 077 && $PY -c 'import secrets; print(secrets.token_urlsafe(48))' > server/.data/pepper)
fi
# Operator's own addresses, one per line (see tools/run_api.js).
ADMINS=""
if [ -f server/.data/admins ]; then
  ADMINS="$(sed 's/#.*//' server/.data/admins | tr -d ' \r' | grep -v '^$' | tr '[:upper:]' '[:lower:]' | paste -sd, -)"
fi
APP_PEPPER="$(cat server/.data/pepper)" APP_DEV_MAIL=1 APP_ADMIN_EMAILS="$ADMINS" exec $PY -m server.app
