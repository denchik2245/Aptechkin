import 'package:aptechka/core/platform/device_words.dart';
import 'package:aptechka/core/utils/date_labels.dart';

/// Where saving the kits to the account stands.
enum CloudSyncPhase {
  /// Not signed in, or the account does not keep kits (only the phone).
  off,

  /// Checking or sending right now.
  syncing,

  /// The account has the same kits as the phone.
  saved,

  /// The last attempt failed (usually no connection); changes wait on the
  /// phone and go out on the next attempt.
  failed,
}

class CloudSyncState {
  const CloudSyncState({
    this.phase = CloudSyncPhase.off,
    this.savedAt,
    this.pending = false,
    this.hasKits = false,
    this.offline = false,
  });

  final CloudSyncPhase phase;

  /// The last time the phone and the account were the same.
  final DateTime? savedAt;

  /// The phone has changes the account does not have yet.
  final bool pending;

  /// Some kits of the phone are kept in the account.
  final bool hasKits;

  /// The last attempt failed for want of a connection.
  final bool offline;

  bool get enabled => phase != CloudSyncPhase.off;

  CloudSyncState copyWith({
    CloudSyncPhase? phase,
    DateTime? savedAt,
    bool? pending,
    bool? hasKits,
    bool? offline,
  }) => CloudSyncState(
    phase: phase ?? this.phase,
    savedAt: savedAt ?? this.savedAt,
    pending: pending ?? this.pending,
    hasKits: hasKits ?? this.hasKits,
    offline: offline ?? this.offline,
  );
}

/// «сегодня в 10:30», «вчера в 21:10», «5 ноября в 10:30».
String cloudSavedLabel(DateTime at, DateTime now) {
  final day = DateTime(at.year, at.month, at.day);
  final today = DateTime(now.year, now.month, now.day);
  final time =
      '${at.hour.toString().padLeft(2, '0')}:'
      '${at.minute.toString().padLeft(2, '0')}';
  final days = today.difference(day).inDays;
  final date = switch (days) {
    0 => 'сегодня',
    1 => 'вчера',
    _ => at.year == now.year ? shortDate(at) : compactDate(at),
  };
  return '$date в $time';
}

/// The status line under the account card on «Настройки» (1155:24011):
/// text and whether the dot is green.
({String text, bool ok}) cloudStatusLine(CloudSyncState sync, DateTime now) {
  if (!sync.enabled || !sync.hasKits) {
    return (text: 'Сохранено только ${onThisDevice()}', ok: false);
  }
  if (sync.phase == CloudSyncPhase.failed) {
    return (
      text: sync.offline
          ? 'Не сохранено в облаке · нет интернета'
          : 'Не сохранено в облаке',
      ok: false,
    );
  }
  if (sync.pending || sync.phase == CloudSyncPhase.syncing) {
    return (text: 'Сохраняем в облаке…', ok: true);
  }
  final at = sync.savedAt;
  return (
    text: at == null
        ? 'Всё сохранено в облаке'
        : 'Всё сохранено в облаке · ${cloudSavedLabel(at, now)}',
    ok: true,
  );
}
