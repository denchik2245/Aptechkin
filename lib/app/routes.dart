/// Every route path in one place. Screens navigate with these constants and
/// helpers instead of string literals, so a path changes in one file.
abstract final class AppRoutes {
  static const onboarding = '/onboarding';
  static const notificationsPrompt = '/onboarding/notifications';

  /// First open in a Safari tab on an iPhone: how to add the site to the
  /// home screen (layout of 1356:16667).
  static const homeScreenTip = '/onboarding/home-screen';

  static const kits = '/';
  static const inventory = '/inventory';
  static const reminders = '/reminders';
  static const settings = '/settings';

  /// «Настройки» (1194:16667 …): nested in the settings tab, so the tab bar
  /// stays. [settingsBackupSaved] and [settingsRestore] need `extra`.
  static const settingsNotifications = '/settings/notifications';
  static const settingsDigest = '/settings/notifications/digest';
  static const settingsLockScreen = '/settings/notifications/lock-screen';
  static const settingsThresholds = '/settings/thresholds';
  static const settingsBackup = '/settings/backup';
  static const settingsBackupSaved = '/settings/backup/saved';
  static const settingsRestore = '/settings/backup/restore';
  static const settingsHelp = '/settings/help';
  static const settingsAbout = '/settings/about';

  /// «Настройки · 4 · Аккаунт» (1194:16670): «Вход для сохранения в
  /// облаке», the e-mail step (not drawn), «Аккаунт» and «Удаление
  /// аккаунта». [settingsSignIn] shows «Аккаунт» once signed in.
  static const settingsSignIn = '/settings/sign-in';
  static const settingsSignInEmail = '/settings/sign-in/email';
  static const settingsAccount = '/settings/account';
  static const settingsAccountDelete = '/settings/account/delete';

  /// «Сохранить аптечки в аккаунт» (1160:24930).
  static const settingsSaveKits = '/settings/account/save';

  /// «Согласие на хранение в облаке» (not drawn): signing the health-data
  /// consent with a code from the letter opens the cloud.
  static const settingsConsent = '/settings/account/consent';

  static const search = '/search';
  static const scanner = '/scanner';

  /// Scanner that returns the GTIN to the caller instead of adding.
  static const scannerPick = '/scanner?pick=1';

  /// «Поиск / Сканер» (1531:24180) «Есть ли дома?»: returns the GTIN to
  /// the all-kits search.
  static const scannerFind = '/scanner?find=1';

  /// The scanner that keeps the packages added so far («Добавлено N»):
  /// after «Сохранить и добавить ещё» and «Сканировать ещё». The plain
  /// [scanner] starts a new batch.
  static const scannerMore = '/scanner?more=1';
  static const addSummary = '/scanner/summary';
  static const places = '/places';

  /// «Состояние аптечки» (863:12157) and one of its categories.
  static String kitState(String kitId) => '/kits/$kitId/state';
  static String kitStateCategory(String kitId, String category) =>
      '/kits/$kitId/state/$category';

  /// «Общий доступ» (1696:26046) of a kit.
  static String kitAccess(String kitId) => '/kits/$kitId/access';

  /// «Доступ к аптечке закрыт» (837:9717).
  static String kitClosed(String kitId) => '/kits/$kitId/closed';

  /// The invitation a link opens (1695:25654), see `inviteLink`.
  static const invitationRoot = '/invite';
  static String invitation(String token) => '$invitationRoot/$token';

  static const medicineSelect = '/medicine/select';

  /// «Поиск по названию» already filled with [query].
  static String medicineSelectQuery(String query) =>
      Uri(path: medicineSelect, queryParameters: {'q': query}).toString();

  /// «Найти по названию» after «Нет в справочнике»: the chosen drug keeps
  /// the scanned [code].
  static String medicineSelectForCode(String code) =>
      Uri(path: medicineSelect, queryParameters: {'code': code}).toString();
  static const medicineVariants = '/medicine/variants';
  static const medicineNew = '/medicine/new';
  static String medicine(String id) => '/medicine/$id';

  /// «Изменить упаковку» (894:18072): the package form in edit mode.
  static String medicineEdit(String id) => '/medicine/$id/edit';

  static const treatmentNew = '/treatment/new';
  static String treatmentEdit(String id) => '$treatmentNew?edit=$id';
  static String treatmentRepeat(String id) => '$treatmentNew?repeat=$id';
  static String course(String id) => '/treatment/course/$id';
  static String courseHistory(String id) => '/treatment/course/$id/history';
  static String notificationPreview(String id) => '/treatment/notification/$id';
}
