# Серверная основа аккаунтов

API аккаунтов на Python 3.11+. SQLite содержит аккаунты, подтверждённые способы входа, одноразовые запросы, сеансы, облачные копии аптечек, записи о подписанных согласиях и подписки web-версии на пуши.

Внешний пакет один — `cryptography`, и только для Web Push (шифрование и подпись VAPID, `webpush.py`; решение пользователя 2026-12-06). На сервере — `apt install python3-cryptography`, локально — `py -3 -m pip install cryptography` (на Mac — `python3 -m pip install --user cryptography`). Без него всё остальное работает, а пуши выключены: строка запуска заканчивается на `web push: off`.

Данные лекарств принимаются от аккаунта, который **подписал согласие на обработку данных о здоровье** (`web/legal/health-consent.html`) кодом из письма, если включено `APP_CLOUD_FOR_ALL=1` (решение пользователя 2026-12-06: запуск с аккаунтами), и от аккаунта администратора. Остальным маршруты облака отвечают 423.

Сервис слушает только `127.0.0.1`, запросы обрабатываются в потоках, обращения к базе — по очереди. На боевом сервере HTTPS и адрес клиента даёт Caddy: [deploy/README.md](../deploy/README.md). С `APP_MODE=production` API не запустится без SMTP, с тестовыми кодами или без `APP_SECURE_COOKIES=1`.

## Запуск из корня проекта

Проще всего — `tools/run_api.sh` (или конфигурация `account-api` в `.claude/launch.json`): pepper создаётся один раз в `server/.data/pepper`, код входа возвращается для адресов `@example.test`. Web-версия ходит сюда через `tools/serve_web.js` (`/api/*`, тот же Host). Вручную:

```bash
export APP_PEPPER="$(python3 -c 'import secrets; print(secrets.token_urlsafe(48))')"
export APP_DEV_MAIL=1
python3 -m server.app
```

Не выводите APP_PEPPER в журнал и не включайте `.env` в Git. Изменение pepper аннулирует существующие коды и сессии; production требует управляемой ротации. SQLite-файл создаётся в игнорируемом `server/.data/` с правами 0600. Переменные перечислены в `.env.example`; автоматического чтения `.env` нет.

```bash
python3 -m unittest discover -s server/tests -v
```

## Администратор

Адреса оператора — в `server/.data/admins` (по одному в строке, `#` — комментарий; папка не в Git), запускатели передают их в `APP_ADMIN_EMAILS`. Для такого адреса:

- вход разрешён при любом домене и в dev-режиме, но код **не возвращается клиенту**: он печатается в консоли сервера (`Код входа администратора …`) или уходит по SMTP, если он настроен. Доказательство — доступ к консоли сервера;
- `GET /api/account` возвращает `cloudEnabled: true`, и аккаунт может хранить аптечки (`/api/cloud`). Удаление аккаунта удаляет и их.

Остальные адреса работают как раньше: dev-код только для `example.test`, облако выключено (423).

## Контракт API

Все POST принимают JSON, ответы — JSON с `Cache-Control: no-store`. Ошибки: `{"error":"machine_readable_code"}`. Нет wildcard CORS; браузерный POST принимается, если Origin совпадает с `http://<Host>` (web-сборка через прокси `tools/serve_web.js`), с `http://127.0.0.1:<порт>` или с `APP_ALLOWED_ORIGINS` (через запятую). Нативный клиент использует Bearer, браузер — HttpOnly cookie.

| Метод и маршрут | Тело / результат |
| --- | --- |
| GET `/api/health` | Development и `cloudEnabled:false` |
| GET `/api/auth/providers` | RU-политика и фактически настроенные провайдеры |
| POST `/api/auth/email/start` | `email`, `purpose:signin\|link\|reauth`; возвращает `challengeId`, `binding`, TTL 600, retry 60. `reauth` — с сеансом и CSRF, адрес берётся из аккаунта, `email` не учитывается |
| POST `/api/auth/email/verify` | `challengeId`, `binding`, `code`, необязательный `device`; возвращает ID аккаунта/сеанса, токен и CSRF либо результат привязки или `reauthenticated` (текущий сеанс снова «свежий»). Запросу с Origin (браузер) токен в теле не отдаётся — только HttpOnly cookie |
| POST `/api/auth/yandex/start` | `purpose:signin\|link`; возвращает `authorizationUrl`, устанавливает привязку в HttpOnly SameSite=Lax cookie |
| GET `/api/auth/yandex/callback` | `state`, `code`; сверяет cookie, меняет код через сервер, проверяет ID и client_id, устанавливает сессию |
| GET `/api/account` | Собственный аккаунт и идентификаторы |
| GET `/api/account/csrf` | Новый CSRF для текущей сессии; прежний аннулируется, нужен после callback/reload |
| POST `/api/account/name` | `name` 1–40 символов; возвращает аккаунт |
| GET `/api/account/sessions` | Только собственные действующие сеансы |
| POST `/api/account/sessions/revoke` | `sessionId`; чужой сеанс не отзывается |
| POST `/api/account/identities/unlink` | `provider`; свежий вход, последний способ защищён |
| POST `/api/auth/logout` | `{}`; завершение текущего сеанса |
| POST `/api/account/delete` | `confirmation:DELETE`; свежий вход, каскадное удаление dev-записей аккаунта |
| POST `/api/auth/email/start` с `purpose:consent` | Сеанс и CSRF; `document: {document:"health", version}` — редакция, которую человек прочитал (иначе 409 `consent_document_changed`); облако не включено — 423. Код уходит на почту аккаунта |
| POST `/api/auth/email/verify` (код согласия) | Записывает подпись: почта, редакция, SHA-256 файла, время, IP (`X-Forwarded-For` при `APP_TRUST_PROXY=1`); возвращает `consent` |
| POST `/api/account/consent/revoke` | `{}`, CSRF: отзыв согласия, облачная копия удаляется сразу; возвращает аккаунт |
| GET `/api/account` (поля облака) | `cloudEnabled` — можно хранить аптечки; `cloudOffered` — сервер предлагает облако; `healthConsentVersion` — текущая редакция; `healthConsent` — `{version, signedAt, current}` или `null` |
| GET `/api/cloud` | Администратор или подписавший текущую редакцию согласия: `revision`, `data` (JSON-документ аптечек аккаунта, формат — `lib/features/accounts/domain/cloud_sync.dart`) и `updatedAt`; ничего не сохранено — `revision: 0`, `data: null`. Остальным 423 |
| POST `/api/cloud/save` | Как `GET /api/cloud`, CSRF: `baseRevision`, `data` (до 8 МБ). Если с `baseRevision` кто-то уже сохранил — 409 `revision_conflict`, клиент сливает новую копию и повторяет |
| POST `/api/account/snapshot`, `/api/account/health-consent` | Всегда 423, облако не включается клиентской галочкой |
| GET `/api/kits` | Общие аптечки аккаунта (свои и чужие): `role` (`owner`/`edit`/`view`), `revision`, `data` (`{"pharmacy","medicines"}`), `owner`, `members`, `changes` (последние 20), владельцу — `invites`. Как и всё ниже, кроме `preview` и `decline`, — только с открытым облаком, иначе 423 |
| POST `/api/kits/share` | `kitId` (UUID), `data`: аптечка становится общей, владелец — аккаунт. Повтор возвращает её как есть |
| POST `/api/kits/save` | `kitId`, `baseRevision`, `data` (до 4 МБ); `view` — 403 `not_allowed`, чужая правка — 409 `revision_conflict`. Разница с прежней копией пишется в `changes` |
| POST `/api/kits/delete`, `/api/kits/leave` | `kitId`: владелец удаляет у всех / участник выходит |
| POST `/api/kits/invite`, `/api/kits/invite/revoke` | `kitId`, `role` → `token` (один раз, хранится хеш; 7 дней, на одного человека) / `inviteId` |
| POST `/api/kits/member`, `/api/kits/member/remove` | `kitId`, `accountId`, `role`: права участника / «Закрыть доступ» |
| POST `/api/invites/preview`, `/api/invites/decline` | `token`, без сеанса: кто и куда приглашает (без лекарств; у отвеченной или старой ссылки — только `status`) / отказ |
| POST `/api/invites/accept` | `token`: аккаунт становится участником. 410 `invite_expired`, `invite_accepted`, `invite_declined`, `invite_revoked` |
| POST `/api/photos/upload`, `/api/photos/get`, `/api/photos/delete` | `id` (UUID), `contentType`, `data` (base64, до 1,5 МБ). Видят автор и участники общей аптечки, где фото стоит на упаковке; удаляет автор |
| GET `/api/push/key` | `publicKey` — открытый ключ VAPID (base64url) для `pushManager.subscribe`; без `cryptography` — 503 `push_not_configured` |
| POST `/api/push/register` | `subscription` (`PushSubscription.toJSON()`: `endpoint`, `keys.p256dh`, `keys.auth`), необязательные `deviceId` и `secret` уже известного устройства; возвращает `deviceId`, `secret`. Принимаются только адреса push-сервисов Apple, Google, Mozilla, Microsoft; новых устройств — не больше 30 за 15 минут с одного IP |
| POST `/api/push/plan` | `deviceId`, `secret`, `items` (до 150): `id`, `at` (Unix-время, с), `kind` (`intake`/`stock`/`digest`), `tag`, `time` (`ЧЧ:ММ`), `count`, `intakes`. Заменяет неотправленные пуши; уже отправленный (тот же `id` и `at`) не повторяется. Текстов сервер не принимает и не хранит (присланные `title`/`body` отбрасываются): он сам пишет общие тексты «Без названий и доз». Устройство не связано с аккаунтом, сеанс не нужен. Возвращает `planned`. Неизвестное устройство — 404 `unknown_device` |
| POST `/api/push/unregister` | `deviceId`, `secret`: подписка и план удаляются |

**Отправка пушей** (`push.py`): поток в `app.py` раз в 15 с отправляет пуши, время которых пришло (`TTL`: приём 1 ч, запас 6 ч, сводка 12 ч; `Urgency: high` у приёма; `Topic` = `tag`). Пуш, опоздавший больше чем на 30 мин / 2 ч / 6 ч (сервер был выключен), пропускается. 404, 410, 400 и 403 от push-сервиса удаляют устройство; нет ответа, 429 и 5xx — до трёх попыток. В журнал пишется только вид пуша, хост push-сервиса и код ответа. Ключ VAPID — `APP_VAPID_KEY` (по умолчанию `vapid.pem` рядом с базой, создаётся при первом запуске, права 0600); адрес для push-сервисов — `APP_PUSH_SUBJECT` (`https://…` или `mailto:`, по умолчанию `https://aptechkin-app.ru/`). Новый ключ ломает подписки, но приложение подписывается заново само при следующем открытии.

Защищённые POST и начало привязки требуют `X-CSRF-Token`. Сессия имеет абсолютный срок 30 дней и предел бездействия 7 дней; чувствительные операции требуют сессии не старше 10 минут. Пока повторный вход создаёт новую сессию; отдельный production challenge реаутентификации ещё нужен. Название устройства — сообщение клиента, а не проверенный fingerprint. GET CSRF не разрешён стороннему origin посредством CORS; frontend читает его только с origin API. При обновлении CSRF в другой вкладке нужно получить актуальный токен.

OTP случайный, шесть цифр, действует десять минут, пять попыток, повторная выдача аннулирует прежний код. Лимиты: пять запросов на адрес и двадцать на IP за 15 минут, пауза 60 секунд. Dev-код возвращается только при `APP_DEV_MAIL=1` и только на `example.test`. Реальные адреса даже при расширении allowlist не получают dev-код. Без SMTP и без dev-режима выдача возвращает 503.

SMTP использует TLS (`SMTP_SSL`, порт 465; `SMTP_STARTTLS=1` — для 587), параметры `SMTP_HOST`, `SMTP_PORT`, `SMTP_FROM`, `SMTP_USER`, `SMTP_PASSWORD`. Тексты писем — свои для входа, подтверждения и подписания согласия (`LETTERS` в `app.py`), в письме только код. Allowlist доменов по умолчанию — только `example.test`; `APP_EMAIL_DOMAINS=*` — любой домен (только без dev-режима). Почему это допустимо и что уточнить у юриста — [docs/launch.md](../docs/launch.md).

Яндекс включается при наличии client ID и secret. Минимальный scope — `login:info`; PKCE S256, state и cookie binding защищают поток, код/состояние одноразовые, срок десять минут. Токен провайдера не сохраняется. Callback не отдаёт токены в URL или JSON браузеру. Для нативного клиента нужен отдельный одноразовый ticket exchange и проверенные app links; текущий callback предназначен для same-origin браузера. Production cookie должен иметь Secure и действовать по HTTPS; текущий HTTP разрешён только loopback.

Токены, CSRF, OTP и nonce хранятся как HMAC-хеши; временный PKCE verifier удаляется при завершении/истечении. Email и внешний subject — персональные данные, хранятся в открытых столбцах SQLite; HMAC не означает шифрование всей БД. Журнал HTTP выключен, чтобы исключить OAuth-коды из URL. Production требует мониторинг без секретов, независимый аудит, шифрование/управление ключами, лимиты на все ресурсоёмкие операции, обработку сбоев почты и процедуры удаления резервных копий.

`migrations/001_accounts.sql` фиксирует будущую PostgreSQL-модель аккаунтов, владения и приватной истории. Она не применяется этим API и не содержит готовой реализации синхронизации или RLS; публичный запуск по ней без серверных проверок прав недопустим.
