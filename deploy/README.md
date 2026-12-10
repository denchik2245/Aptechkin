# Боевой сервер «Аптечкина»

## Наш сервер (с 2026-12-06)

| | |
|---|---|
| Хостинг | Beget, облако, Санкт-Петербург, 1 ядро / 1 ГБ / 10 ГБ NVMe, 480 ₽/мес (посуточно); бесплатные автоматические копии сервера у Beget |
| Адрес | `31.128.36.31`, домен **aptechkin-app.ru** (+ `www`), DNS — в панели Beget (A-записи на этот IP) |
| Вход | `ssh -i ~/.ssh/aptechkin_server root@31.128.36.31` — только по ключу, пароли в SSH выключены. У каждого компьютера свой ключ под этим именем: Windows и Mac (с 2026-12-10, строка `aptechkin-mac-2026-12-10` в `authorized_keys`) |
| Состояние | Caddy, API (`aptechkin-api`, `APP_MODE=production`), копии базы (`aptechkin-backup.timer`), ufw (22, 80, 443). Почта для кодов — Яндекс Почта `aptechkin-app@yandex.ru` (отдельный профиль Яндекс ID «Аптечкин Приложение» на телефоне пользователя), пароль приложения записан командой `aptechkin-set-smtp` на сервере (спрашивает пароль, проверяет вход в smtp.yandex.ru, включает production). Сменить пароль: `ssh -t -i ~/.ssh/aptechkin_server root@31.128.36.31 aptechkin-set-smtp` |

Обновить сервер с компьютера (из корня проекта, Git Bash):

```bash
# код API
tar --exclude='.data' --exclude='__pycache__' --exclude='tests' -cf - server deploy | ssh -i ~/.ssh/aptechkin_server root@31.128.36.31 'tar -xf - -C /srv/aptechkin/app && systemctl restart aptechkin-api'
# web-версия (после flutter build web)
tar -cf - -C build/web . | ssh -i ~/.ssh/aptechkin_server root@31.128.36.31 'rm -rf /srv/aptechkin/web.new && mkdir /srv/aptechkin/web.new && tar -xf - -C /srv/aptechkin/web.new && rm -rf /srv/aptechkin/web && mv /srv/aptechkin/web.new /srv/aptechkin/web && chmod -R a+rX /srv/aptechkin/web && systemctl restart aptechkin-api'
```

На Mac перед `tar` — `export COPYFILE_DISABLE=1`, иначе на сервер попадут файлы `._*`. Строки «Ignoring unknown extended header keyword» при распаковке безвредны, их убирает `tar --no-xattrs`. Последняя выкладка только web — 2026-12-11 (`cbbaca6`), прежняя версия в `web.prev-20261210-203022` (время сервера, UTC).

Если меняется база или согласие, код и web-версию переключать вместе: загрузить в `app.new` и `web.new`, остановить API, снять копию базы в `backups/accounts-before-….sqlite.gz`, переименовать папки (`app` → `app.prev-…`, `app.new` → `app`, так же `web`), запустить API. Откат — вернуть папки и копию базы. Так выложено 2026-12-10 (`app.prev-20261210-053339`, `web.prev-20261210-053339`).

Копии базы удаляются через 14 дней, только если имя заканчивается на `.sqlite.gz`. `accounts-before-push-20261208-083858.sqlite` без сжатия останется — удалить руками до 2026-12-22 (срок обещан в политике).

## Как устроено

Один виртуальный сервер в России: Caddy отдаёт web-версию и юридические страницы по HTTPS и передаёт `/api/*` на API аккаунтов (`server/`, Python 3.11+ с пакетом `cryptography` для Web Push, SQLite). Для начала хватает самого маленького тарифа: 1 vCPU, 1–2 ГБ памяти, 10–20 ГБ диска, Ubuntu 24.04.

```text
телефон / браузер ──HTTPS──► Caddy :443 ──► /srv/aptechkin/web   (web-версия, /legal/*.html)
                                        └─► 127.0.0.1:8030       (server/app.py, /api/*)
                                                 └─ /srv/aptechkin/data/accounts.sqlite
                                                    резервные копии: /srv/aptechkin/backups, 14 дней
```

## 1. Купить и настроить

1. **Сервер в РФ** (Timeweb Cloud, Selectel, Yandex Cloud, VK Cloud и т. п.). Ubuntu 24.04, вход по SSH-ключу.
2. **Домен** (например, `.ru`). A-запись домена и `www` → IP сервера.
3. **Почта для отправки кодов**: российский сервис рассылки с SMTP (например, Yandex Cloud Postbox, Unisender Go) или почта для домена. Нужны: хост, порт, логин, пароль и адрес отправителя на вашем домене. В DNS добавить записи SPF, DKIM и DMARC, которые выдаст сервис, иначе письма попадут в «Спам».

## 2. Установка (один раз, под root)

```bash
apt update && apt install -y python3 python3-cryptography caddy git
adduser --system --group --home /srv/aptechkin aptechkin
mkdir -p /srv/aptechkin/{app,web,data,backups} /etc/aptechkin
chmod 755 /srv/aptechkin          # adduser создаёт 750 — Caddy не прочитал бы web
chown aptechkin:aptechkin /srv/aptechkin/{data,backups}
chmod 700 /srv/aptechkin/{data,backups}

# Код сервера (только server/ и deploy/ нужны на сервере)
git clone <репозиторий> /srv/aptechkin/app

# Настройки
cp /srv/aptechkin/app/deploy/aptechkin.env.example /etc/aptechkin/aptechkin.env
chmod 600 /etc/aptechkin/aptechkin.env
nano /etc/aptechkin/aptechkin.env      # домен, APP_PEPPER, SMTP_*, APP_ADMIN_EMAILS

# API и резервные копии
cp /srv/aptechkin/app/deploy/aptechkin-api.service /srv/aptechkin/app/deploy/aptechkin-backup.{service,timer} /etc/systemd/system/
systemctl daemon-reload
systemctl enable --now aptechkin-api aptechkin-backup.timer

# HTTPS и сайт
cp /srv/aptechkin/app/deploy/Caddyfile /etc/caddy/Caddyfile
sed -i 's/aptechkin.example/ВАШ-ДОМЕН/g' /etc/caddy/Caddyfile
systemctl reload caddy

# Только 22, 80, 443 снаружи
ufw allow OpenSSH && ufw allow 80 && ufw allow 443 && ufw enable
```

API не запустится, если в `APP_MODE=production` не настроена почта, включены тестовые коды или не включены Secure cookie: `journalctl -u aptechkin-api` покажет, чего не хватает.

## 3. Выкладка web-версии

На своём компьютере, из корня проекта:

```bash
./.tooling/flutter/bin/flutter build web --release --wasm --no-web-resources-cdn
rsync -az --delete build/web/ root@ВАШ-ДОМЕН:/srv/aptechkin/web/
ssh root@ВАШ-ДОМЕН systemctl restart aptechkin-api   # перечитать редакцию согласия
```

`web/legal/*.html` попадают в сборку как есть: политика — `https://ВАШ-ДОМЕН/legal/privacy.html` (эту ссылку указать в RuStore), соглашение — `/legal/terms.html`, согласие — `/legal/health-consent.html`.

**Правка текста согласия.** API при запуске читает из `health-consent.html` редакцию (`<meta name="document-version">`) и контрольную сумму файла и записывает их в каждую подпись. Если меняете смысл согласия, поменяйте дату редакции: облако у всех закроется, пока они не подпишут новую. Опечатку можно поправить без смены даты — тогда у новых подписей будет новая контрольная сумма; старая версия файла должна сохраниться в Git, чтобы по сумме можно было показать, что именно подписано.

## 4. Сборка для Android (RuStore)

Ключ подписи создаётся **один раз** и хранится вне репозитория. Потеряете ключ — не сможете выпускать обновления под тем же приложением.

```bash
keytool -genkey -v -keystore ~/aptechkin-release.jks -keyalg RSA -keysize 4096 -validity 10000 -alias aptechkin
```

`android/key.properties` (в `.gitignore`):

```properties
storeFile=/Users/<вы>/aptechkin-release.jks
storePassword=...
keyAlias=aptechkin
keyPassword=...
```

Сборка с адресом сервера (`version:` в `pubspec.yaml` — `1.0.0+1`; для каждой новой загрузки в RuStore увеличивайте число после `+`):

```bash
ANDROID_HOME=$PWD/.tooling/android-sdk JAVA_HOME=$(/usr/libexec/java_home -v 17) \
  ./.tooling/flutter/bin/flutter build apk --release --dart-define=APTECHKIN_API=https://ВАШ-ДОМЕН/api/
```

Без `--dart-define` в приложении не будет входа в аккаунт (и ссылок на документы). APK — `build/app/outputs/flutter-apk/app-release.apk`; RuStore принимает и AAB (`flutter build appbundle` с тем же `--dart-define`).

## 5. Проверка после запуска

- `https://ВАШ-ДОМЕН/api/health` → `{"mode": "production", "cloudEnabled": true}`.
- Web Push: в `journalctl -u aptechkin-api` строка запуска заканчивается на `web push: on`, `https://ВАШ-ДОМЕН/api/push/key` отдаёт `publicKey`. Ключ VAPID лежит в `/srv/aptechkin/data/vapid.pem` и в резервную копию базы не входит: если он потеряется, приложения подпишутся заново при следующем открытии. Проверка на iPhone — в [docs/progress/code.md](../docs/progress/code.md), «Web Push на iPhone и в браузерах».
- Вход по почте на своём адресе: письмо приходит, не в «Спаме».
- «Настройки» → «Аккаунт»: согласие подписывается кодом, аптечки сохраняются; на втором устройстве появляются.
- `ls /srv/aptechkin/backups` на следующий день — есть копия.
- Восстановление из копии (проверить один раз до запуска): остановить API, `gunzip -c копия.sqlite.gz > /srv/aptechkin/data/accounts.sqlite`, `chown aptechkin:`, запустить.

## Что сервер не делает (и чем это закрыто)

- **Мониторинг.** Нет оповещений, если API упал. Минимум — бесплатная внешняя проверка `https://ВАШ-ДОМЕН/api/health` раз в 5 минут с письмом при ошибке.
- **Копия вне сервера.** Копии лежат на том же диске; при потере сервера пропадут. В `backup.sh` есть заготовка для объектного хранилища в РФ (rclone).
- **Нагрузка.** Один процесс и SQLite выдержат тысячи пользователей с редкой синхронизацией; при росте — PostgreSQL (`server/migrations/001_accounts.sql`) и несколько процессов.
- **Шифрование диска.** Зависит от провайдера; базу можно разместить на зашифрованном томе.
