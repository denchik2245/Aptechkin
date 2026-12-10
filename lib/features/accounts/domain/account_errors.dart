/// An answer of the account server that is not a success, or no answer.
class AccountApiException implements Exception {
  const AccountApiException(this.code, {this.status = 0});

  /// No connection to the server (or the web proxy could not reach it).
  const AccountApiException.network() : this('network');

  /// Machine-readable code from `{"error": "…"}`.
  final String code;

  /// HTTP status; 0 when there was no answer.
  final int status;

  /// The session is gone: the person has to sign in again.
  bool get sessionLost => code == 'session_expired';

  bool get needsReauth => code == 'reauthentication_required';

  bool get isNetwork => code == 'network' || code == 'api_unavailable';

  String get message => accountErrorText(code);

  @override
  String toString() => 'AccountApiException($status, $code)';
}

/// Russian text for a server error code, for a field caption or a toast.
String accountErrorText(String code) => switch (code) {
  'invalid_email' => 'Проверьте адрес почты',
  'development_requires_test_address' =>
    'Тестовый сервер: вход только с адресами @example.test',
  'email_domain_not_enabled' => 'Вход с этой почтой пока недоступен',
  'consent_document_changed' =>
    'Текст согласия обновился. Откройте экран ещё раз',
  'health_data_processing_not_enabled' => 'Сохранение в облаке пока недоступно',
  'try_later' => 'Слишком много попыток. Попробуйте через минуту',
  'invalid_or_expired_code' => 'Код не подошёл или устарел. Запросите новый',
  'mail_transport_not_configured' ||
  'mail_delivery_failed' => 'Не удалось отправить письмо. Попробуйте позже',
  'session_expired' => 'Вход истёк. Войдите снова',
  'reauthentication_required' => 'Подтвердите вход кодом из письма',
  'email_identity_missing' => 'У аккаунта нет почты для подтверждения',
  'invalid_name' => 'Имя — от 1 до 40 символов',
  'invite_not_found' => 'Приглашение не найдено',
  'invite_expired' => 'Ссылка устарела. Попросите новую',
  'invite_accepted' ||
  'invite_declined' => 'На это приглашение уже ответили. Попросите новое',
  'invite_revoked' => 'Приглашение отозвано',
  'own_kit' => 'Это ваша аптечка',
  'kit_not_found' => 'Аптечка больше недоступна',
  'too_many_invites' => 'Слишком много приглашений без ответа',
  'network' || 'api_unavailable' => 'Нет связи с сервером. Проверьте интернет',
  _ => 'Что-то пошло не так. Попробуйте ещё раз',
};

/// Quick check before sending; the server checks the address again.
bool looksLikeEmail(String value) =>
    RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]{2,}$').hasMatch(value.trim());

/// Six digits of a one-time code, spaces ignored.
String? normalizeOneTimeCode(String value) {
  final digits = value.replaceAll(RegExp(r'\s'), '');
  return RegExp(r'^\d{6}$').hasMatch(digits) ? digits : null;
}
