#!/bin/sh
# Ежедневная копия базы аккаунтов: согласованная копия SQLite (backup API,
# работает при запущенном API), сжатая, хранится 14 дней — так обещает
# политика конфиденциальности (раздел 7). Запуск — aptechkin-backup.timer.
set -eu

DB=${APP_DATABASE:-/srv/aptechkin/data/accounts.sqlite}
DIR=${BACKUP_DIR:-/srv/aptechkin/backups}
KEEP_DAYS=14

umask 077
mkdir -p "$DIR"
stamp=$(date +%Y-%m-%d)
tmp="$DIR/accounts-$stamp.sqlite"

python3 - "$DB" "$tmp" <<'EOF'
import sqlite3, sys
source = sqlite3.connect(f'file:{sys.argv[1]}?mode=ro', uri=True)
target = sqlite3.connect(sys.argv[2])
source.backup(target)
target.close()
source.close()
EOF
gzip -f "$tmp"

# Старше 14 дней — удалить.
find "$DIR" -name 'accounts-*.sqlite.gz' -mtime +$((KEEP_DAYS - 1)) -delete

# Копия вне сервера (рекомендуется, в РФ): например, в объектное хранилище
# того же провайдера. Раскомментируйте и настройте rclone:
# rclone copy "$DIR/accounts-$stamp.sqlite.gz" aptechkin-backup:aptechkin/ && \
#   rclone delete --min-age ${KEEP_DAYS}d aptechkin-backup:aptechkin/
