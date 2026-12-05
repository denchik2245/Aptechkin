#!/bin/sh
# Development account server (server/) for local testing of sign-in.
# The pepper is generated once and kept in server/.data/ (not in Git), so
# sessions survive a restart. Codes are shown in the app only for
# addresses at example.test (APP_DEV_MAIL=1); real mail is not sent.
set -eu
cd "$(dirname "$0")/.."
mkdir -p server/.data
if [ ! -s server/.data/pepper ]; then
  (umask 077 && python3 -c 'import secrets; print(secrets.token_urlsafe(48))' > server/.data/pepper)
fi
APP_PEPPER="$(cat server/.data/pepper)" APP_DEV_MAIL=1 exec python3 -m server.app
