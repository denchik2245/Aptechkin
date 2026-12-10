# Аптечкин — заметки для работы над проектом

Flutter-приложение для учёта домашних лекарств. Основная платформа — **Android**, на **iPhone открывается web-версия** (Flutter Web). Язык интерфейса и общения — русский.

Текущая задача: **навести порядок и довести до конца исследование (Google Таблица), макеты (Figma) и код**, код — переносом макетов из Figma в точности, раздел за разделом. Перед переносом проведён рефакторинг (дизайн-система, маршруты, чистые операции над состоянием).

## Команды

Flutter SDK лежит в `.tooling/flutter` (не в Git, не в PATH). Работаем на двух компьютерах: на Mac и на Windows (Git Bash, Flutter 3.50.2 из архива flutter.dev, поставлен 2026-12-05; `pubspec.lock` после него отличается тремя версиями пакетов SDK — `meta`, `test_api`, `vector_math`). На Flutter 3.50 `analyze` выводит ~116 сообщений «material.dart is deprecated» — это не ошибки, переход на `material_ui` отложен:

```bash
./.tooling/flutter/bin/flutter analyze
./.tooling/flutter/bin/flutter test
./.tooling/flutter/bin/flutter build web --release --wasm --no-web-resources-cdn
```

`--no-web-resources-cdn`: движок CanvasKit отдаём сами, а не с gstatic.com (из России может быть медленно или недоступно). `--wasm` собирает и WebAssembly, и JS: Chrome берёт WebAssembly, Safari на iPhone — JS, пока не открыть сайт с `?wasm=1` (`?wasm=0` — JS везде, `?wasm=auto` — как решит Flutter; запоминается на устройстве, см. `web/flutter_bootstrap.js`). Там же `?dpr=2` / `?dpr=1.5` — рисовать с меньшей плотностью (проверка плавности на iPhone), `?dpr=0` — как у экрана; `?fps=1` — счётчик кадров внизу слева (`FrameMeter`).

APK (SDK тоже в `.tooling`, в PATH его нет; в `platforms/` есть копия `android-37.0` под именем `android-37` — её ищет `permission_handler_android`):

```bash
ANDROID_HOME=$PWD/.tooling/android-sdk JAVA_HOME=$(/usr/libexec/java_home -v 17) ./.tooling/flutter/bin/flutter build apk --release
```

На Windows (с 2026-12-08) JDK 17 тоже в `.tooling`: `ANDROID_HOME=$PWD/.tooling/android-sdk JAVA_HOME=$PWD/.tooling/jdk-17 ./.tooling/flutter/bin/flutter build apk --release`. Ключ подписи RuStore — `C:\Users\denis\aptechkin-release.jks`, пароль — только в `android/key.properties` (не в Git); на Mac нужны копия ключа и свой `key.properties` с путём к ней. Пароль в чат и в документы не выводить.

Просмотр web-сборки: `.claude/launch.json` → конфигурация `web-release` (`node tools/serve_web.js`, порт 5180; сервер сжимает файлы gzip и отвечает 304 по ETag, с телефона в той же Wi-Fi — `http://<IP Mac>:5180`). После пересборки в браузере сбрасывать service worker и кэш, иначе показывается старая версия:

```js
for (const r of await navigator.serviceWorker.getRegistrations()) await r.unregister();
for (const k of await caches.keys()) await caches.delete(k);
location.reload();
```

Сервер аккаунтов для разработки (`server/`, Python без пакетов): конфигурация `account-api` (`tools/run_api.js` — Node, работает и на Windows, где у панели нет `sh`; из терминала можно `tools/run_api.sh`; порт 8030; Python — `python3` или `py -3`). `web-release` передаёт ему `/api/*`, так что вход в web работает на том же адресе; код входа показывается для адресов `@example.test`. Облако — у аккаунтов, подписавших согласие на данные о здоровье кодом из письма (в dev включено, `APP_CLOUD_FOR_ALL=0` — только администратор), и у администратора: адрес в `server/.data/admins`, его код входа печатается в консоли сервера (`preview_logs` у `account-api`), см. `server/README.md`. Юридические страницы — `web/legal/*.html` (редакцию согласия сервер читает из `<meta name="document-version">`; смысл поменялся — смените дату). Боевой сервер — `deploy/README.md` (Beget, `aptechkin-app.ru`, вход `ssh -i ~/.ssh/aptechkin_server root@31.128.36.31`, команды обновления), чек-лист запуска — `docs/launch.md`. Сборка для RuStore: `--dart-define=APTECHKIN_API=https://aptechkin-app.ru/api/`. Android-сборке адрес сервера задаётся `--dart-define=APTECHKIN_API=http://<IP Mac>:5180/api/`. Тесты сервера: `python3 -m unittest discover -s server/tests` (на Windows — `py -3 -m unittest …`).

Если проект переносили в другую папку и сборка пишет «Error reading …/flutter/lib/widgets.dart» — `flutter pub get` (в `.dart_tool` остался старый путь).

Чтобы пропустить онбординг в браузере: `localStorage.setItem('flutter.aptechka_onboarding_completed_v1','true')`.
Если панель браузера скрыта, страница рисуется с задержкой, и скриншоты бывают устаревшими. В панели нет камеры, поэтому сканер там всегда показывает ошибку камеры.

## Git

- Рабочая ветка: `main` (содержимое `refactor/figma-port` перенесено в неё 2026-11-23, другие ветки удалены). Ничего не коммитим без просьбы.
- UX-исследование (аудитория, интервью, гипотезы) — в [Google Таблице](https://docs.google.com/spreadsheets/d/1og3PHNSFE21zZF7H7mJC8ODTAqofRC9tDWoLGc3ctyc/edit?usp=sharing), а не в репозитории.
- `core.autocrlf=true`, и в индексе часть файлов хранится с CRLF, часть с LF. **Не перезаписывать окончания строк массово**: если правите файл скриптом, сохраняйте его исходные окончания. Иначе `git status` показывает десятки «изменённых» файлов. Лечится `git checkout -- <файл>` для файлов без реальных правок.
- В bash-однострочниках с `node -e` не писать `${...}` и `$var` внутри строк: bash подставит переменные. Скрипт кладите в файл через heredoc с `<<'EOF'`.

## Архитектура и правила кода

```text
lib/
  app/            router.dart (GoRouter), routes.dart (все пути — только через AppRoutes)
  core/design/    токены Figma: AppPalette (context.palette), AppTypography, AppRadius, AppSpacing
  core/ui/        компоненты Figma (см. ниже) — экраны собираются из них
  core/theme/     ThemeData поверх токенов
  core/widgets/   DesignIcon (SVG из assets/icons/figma), RoundIconButton (стеклянная 44)
  features/<feature>/{domain,data,application,presentation}
```

- **Цвета** только из `context.palette` (светлая и тёмная тема уже заданы). Никаких `Color(0x…)` и проверок `Brightness.dark` в экранах.
- **Текст** только `AppTypography.<стиль>.copyWith(color: palette.…)`. Стили названы как в Figma: h1, h1Tight, h2, h3, headline, bodyLarge, bodyMedium, paragraph, bodySmall, labelLarge, labelMedium, caption, button, buttonSmall. «Line height 100» в Figma = естественная высота строки (height не задаём).
- **Навигация** через `AppRoutes` (`context.push(AppRoutes.medicine(id))`), без строковых путей.
- **Логика состояния** — чистые функции/extension в `domain` (пример: `kit_operations.dart`, `package_status.dart`, `scanner/domain/scanned_code.dart`). `AppController` только вызывает их и сохраняет результат через `_commit`. Новую логику покрываем unit-тестами без Riverpod.
- **Разрушительные действия** возвращают снимок состояния (`deletePharmacy`, `removePackage`) → тост с «Отменить» вызывает `restoreSnapshot`.
- Данные меняются → `touchKit(kitId, now)`, чтобы обновлялось «Проверено …».
- **Тексты для чисел** склоняются по-русски (`russianCount`, `amountLabel`, `checkedAgoLabel`).
- **Доступность**: у кнопок-иконок `Semantics`/tooltip, крупный шрифт не должен ломать вёрстку (тесты гоняют textScale 1.3 и узкий экран 320).
- Первый запуск — пустая аптечка «Дом». Виджет-тесты работают на прежних демо-данных: `SharedPreferences.setMockInitialValues(demoPreferences())` из `test/support/demo_state.dart`.
- Устройство-зависимые флаги (онбординг, запрос уведомлений, пояснение камеры) — в `OnboardingStore`, а не в `AppState`. В тестах `OnboardingStore.load()` не вызывается, поэтому онбординг не мешает.

### Компоненты `core/ui` (соответствие Figma)

| Figma | Код |
|---|---|
| btn (primary/secondary/destructive, с иконкой) | `AppButton`, `AppButton.secondary`, `AppButton.destructive` |
| text btn | `AppTextButton` |
| пустое состояние списка курсов (кружок или картинка, заголовок 22, кнопки) | `StateCard` (`core/ui/state_card.dart`) |
| sheet + sheet header | `showAppSheet(context:, title:, builder:)`, `SheetHeader` |
| алерт удаления | `showAppAlert` |
| toast | `showAppToast(context, text, actionLabel:, onAction:)` |
| radio card (+ badge, footer, choice) | `RadioCard`, `ChoiceRow` |
| action row в группе | `ActionGroup` + `ActionRow` |
| chip | `AppChip` (`tintIcon` для одноцветных иконок) |
| search field | `AppSearchField` |
| синяя текстовая ссылка («Нет в справочнике? Заполнить вручную») | `AppLinkButton` |
| catalog item (list) | `features/inventory/presentation/widgets/catalog_item.dart` (`CatalogListItem`) |
| status banner (warning/fail/info/ok, стрелка, крестик) | `StatusBanner` (`showArrow`, `onClose`) |
| filter chip | `AppFilterChip` (`core/ui/filter_chip.dart`) |
| info row | `InfoRow` (`core/ui/info_row.dart`) |
| эффекты `shadow / soft · strong · lifted · control · segment` | `AppShadows.soft(palette)` и т. д. (`core/design/app_shadows.dart`) |
| иконка приложения (в `push` и «О приложении») | `AppIconImage` (`core/widgets/app_icon_image.dart`, `assets/brand/app-icon.png`) |
| settings row / settings divider / группа, секция настроек | `SettingsRow`, `SettingsGroup` (`.icons`), `SettingsSection`, `SettingsCard`, `SettingsIconTile` (`core/ui/settings_list.dart`) |
| account (без входа / с аккаунтом), profile, аватар с буквой | `SettingsAccountCard`, `AccountHeader`, `AccountAvatar` (`core/ui/settings_list.dart`) |
| field (empty / filled / error) | `AppField` (`placeholderWhenEmpty`, `required`, `error`) |
| Expiration date | `ExpirySummary` |
| pagination | `PageDots` |
| swipe action + свайп | `SwipeActionButton`, `SwipeReveal` |
| nav bar / title, nav bar / modal, nav bar / card | `TitleNavBar`, `TitleNavBar.modal`, `TitleNavBar.card` |
| Arrow | `ChevronArrow` |
| карточка с иллюстрацией 230 над краем (камера, приглашение, «Доступ закрыт») | `IllustratedCard` |
| пустое состояние с картинкой | `EmptyStateCard` |
| select | `AppSelect` |
| segmented | `AppSegmented` |
| Wheel (барабаны «Срок годности», «Дата вскрытия») | `FlatWheel`, `WheelPair` (`core/ui/flat_wheel.dart`) |
| выбор времени и даты (вместо `showTimePicker` / `showDatePicker`) | `showTimeSheet`, `showDateSheet` (`core/ui/date_time_sheets.dart`) |
| выбор из короткого списка, ввод текста или числа в шторке (вместо `AlertDialog`) | `showChoiceSheet`, `showTextSheet`, `showNumberSheet` (`core/ui/input_sheets.dart`) |
| switch row | `SwitchRow` |
| stock control (count / level / off) | `StockCounter`, `StockLevelBar`, `StockOffCard` |
| how to use / заметка, specs | `InfoCard`, `SpecsCard` |
| section формы, подпись/ошибка под полем | `FormSection`, `FieldCaption` |
| catalog item (form) | `features/inventory/presentation/widgets/catalog_item.dart` (`CatalogItemCard`) |
| medicine card | `features/inventory/presentation/widgets/package_card.dart` (`PackageCard`, `PackagePhoto`, `PackagePhoto.gtin`) |
| kit card | `features/home/presentation/widgets/kit_card.dart` |
| pack hero, pack facts, opened block | `features/inventory/presentation/widgets/package_hero.dart` (`PackageHero`, `PackageFacts`, `OpenedBlock`) |
| radio row | `RadioRow`, `RadioRowGroup` (`core/ui/radio_row.dart`) |
| settings row `trailing=check` (выбор строкой с галочкой, в т. ч. вне настроек) | `SettingsRow` (`SettingsTrailing.check`) |
| tab bar (Аптечка / Поиск / Лечение / Настройки) | `AppNavigationBar` (`features/shell/presentation/app_shell.dart`) |
| nav bar / kit, kit switcher | `features/inventory/presentation/pharmacy_inventory_screen.dart` |
| kit name field, icon tile | `KitNameField`, `KitIconView` (`features/home/presentation/kit_sheets.dart`, `widgets/kit_icon_view.dart`) |
| push, kit chip | `PushPreview`, `KitChip` (`features/onboarding/presentation/onboarding_widgets.dart`) |
| day cell, intake row, intake now | `DayCell`, `IntakeRow`, `IntakeNowCard` (`features/reminders/presentation/widgets/today_widgets.dart`) |
| course card | `CourseCard` (`features/reminders/presentation/widgets/course_card.dart`) |
| category row | `CategoryRow` (`features/inventory/presentation/widgets/category_row.dart`) |
| toggle (переключатель) | внутри `SwitchRow` и `SettingsRow` |

Системные окна Flutter (`showTimePicker`, `showDatePicker`, `AlertDialog`, `SnackBar`) не используем: только `showAppSheet` и шторки выше, `showAppAlert`, `showAppToast`. В `features/reminders/presentation/treatment_widgets.dart` остались только страница, секция, карточка и подпись экранов курса на токенах (2026-12-10). Итог сверки компонентов — в [figma.md](docs/progress/figma.md), «Компоненты — сверка 2026-11-30».

Новый повторяющийся элемент из Figma сначала добавляем в `core/ui`, потом используем.

## Как переносить раздел из Figma

Файл: `tAZysbFzUOJg6xv4iN6YU7`, страница «Дизайн» `671:828`. Полная выгрузка структуры страницы большая, поэтому обходим её скриптом (`get_metadata` → JSON → node).

1. `create_session` (fileKey), загрузить навык `skill://figma/figma-design-to-code/SKILL.md`.
2. Перечислить кадры раздела по metadata. `get_design_context` вызывать на **подузлах** (sheet, body, card), а не на целом кадре, чтобы не тянуть статус-бар и таб-бар каждый раз.
3. Ассеты скачивать сразу (`curl -sSfL`, ссылки живут 7 дней) в `assets/icons/figma/…` или `assets/illustrations/…`. **Новую папку обязательно добавить в `pubspec.yaml`**, иначе иконки молча не отображаются.
4. SVG, выгруженные через `download_assets` с `defaultFormat: svg`, содержат фон секции: серый `rect #B9B9B9` и пути, начинающиеся с `M-`. Их нужно вычистить (так сделано для `form/` и `purpose/`).
5. «illustration placeholder» в Figma — не картинка. Подставляем ближайшую существующую иллюстрацию и сообщаем об этом пользователю.
6. Проверка: `analyze`, `test`, затем web-сборка 390×844 и сравнение со скриншотом Figma.
7. Обновить `docs/design-system.md` (раздел про перенесённый экран) и [`docs/progress/code.md`](docs/progress/code.md).

## Прогресс

Где мы остановились — в [`docs/progress/`](docs/progress/README.md). **В начале сессии прочитать `docs/progress/README.md`**, в конце — обновить «Где остановились» и журнал.

- [research.md](docs/progress/research.md) — Google Таблица с исследованиями.
- [figma.md](docs/progress/figma.md) — макеты в Figma и чего в них не хватает.
- [code.md](docs/progress/code.md) — перенесённые разделы, следующий шаг, отложенное и отличия кода от макета.
