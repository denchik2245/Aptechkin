import 'dart:convert';

import 'package:aptechka/features/inventory/domain/app_state.dart';
import 'package:aptechka/features/inventory/domain/pharmacy.dart';
import 'package:shared_preferences/shared_preferences.dart';

abstract interface class MedicineRepository {
  Future<AppState> load();
  Future<void> save(AppState state);
}

class LocalMedicineRepository implements MedicineRepository {
  LocalMedicineRepository(this._preferences, {this.profileScopeId = 'guest'});

  final String profileScopeId;

  static const guestKey = 'aptechka_state_v1';

  String get _storageKey => profileScopeId == 'guest'
      ? guestKey
      : 'aptechka_profile_${profileScopeId}_state_v1';
  final SharedPreferences _preferences;

  @override
  Future<AppState> load() async {
    final raw = _preferences.getString(_storageKey);
    if (raw == null) {
      // First launch: one empty kit «Дом», as after the onboarding in Figma
      // (the list is empty until the first package is added).
      final guest = profileScopeId == 'guest';
      final pharmacyId = guest ? 'home' : 'home:$profileScopeId';
      final initial = AppState(
        profileScopeId: profileScopeId,
        pharmacies: [
          Pharmacy(
            id: pharmacyId,
            name: guest ? 'Дом' : 'Моя аптечка',
            ownerLabel: 'Вы',
            isShared: false,
            canEdit: true,
            ownerAccountId: guest ? null : profileScopeId,
          ),
        ],
        selectedPharmacyId: pharmacyId,
        medicines: const [],
        reminders: const [],
        intakeRecords: const [],
      );
      await save(initial);
      return initial;
    }
    final loaded = AppState.fromJson(
      Map<String, Object?>.from(jsonDecode(raw) as Map),
    );
    if (loaded.profileScopeId != profileScopeId) {
      throw StateError('Данные принадлежат другому профилю');
    }
    final defaultId = loaded.settings.defaultPharmacyId;
    return defaultId != null &&
            loaded.pharmacies.any((item) => item.id == defaultId)
        ? loaded.copyWith(selectedPharmacyId: defaultId)
        : loaded;
  }

  @override
  Future<void> save(AppState state) async {
    if (state.profileScopeId != profileScopeId) {
      throw StateError('Нельзя сохранить записи в другом профиле');
    }
    final saved = await _preferences.setString(
      _storageKey,
      jsonEncode(state.toJson()),
    );
    if (!saved) throw StateError('Не удалось сохранить данные на устройстве');
  }

  Future<void> deleteProfileData() async {
    if (profileScopeId == 'guest') {
      throw StateError('Гостевые данные сохраняются');
    }
    if (!await _preferences.remove(_storageKey)) {
      throw StateError('Не удалось удалить записи профиля');
    }
  }
}
