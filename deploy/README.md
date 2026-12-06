# Боевой сервер «Аптечкина»

Один виртуальный сервер в России: Caddy отдаёт web-версию и юридические страницы по HTTPS и передаёт `/api/*` на API аккаунтов (`server/`, Python 3.11+ без пакетов, SQLite). Для начала хватает самого маленького тарифа: 1 vCPU, 1–2 ГБ памяти, 10–20 ГБ диска, Ubuntu 24.04.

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
apt update && apt install -y python3 caddy git
adduser --system --group --home /srv/aptechkin aptechkin
mkdir -p /srv/aptechkin/{app,web,data,backups} /etc/aptechkin
chown aptechkin:aptechkin /srv/aptechkin/{data,backups}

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
- Вход по почте на своём адресе: письмо приходит, не в «Спаме».
- «Настройки» → «Аккаунт»: согласие подписывается кодом, аптечки сохраняются; на втором устройстве появляются.
- `ls /srv/aptechkin/backups` на следующий день — есть копия.
- Восстановление из копии (проверить один раз до запуска): остановить API, `gunzip -c копия.sqlite.gz > /srv/aptechkin/data/accounts.sqlite`, `chown aptechkin:`, запустить.

## Что сервер не делает (и чем это закрыто)

- **Мониторинг.** Нет оповещений, если API упал. Минимум — бесплатная внешняя проверка `https://ВАШ-ДОМЕН/api/health` раз в 5 минут с письмом при ошибке.
- **Копия вне сервера.** Копии лежат на том же диске; при потере сервера пропадут. В `backup.sh` есть заготовка для объектного хранилища в РФ (rclone).
- **Нагрузка.** Один процесс и SQLite выдержат тысячи пользователей с редкой синхронизацией; при росте — PostgreSQL (`server/migrations/001_accounts.sql`) и несколько процессов.
- **Шифрование диска.** Зависит от провайдера; базу можно разместить на зашифрованном томе.
