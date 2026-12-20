import 'dart:convert';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:aptechka/app/app.dart';
import 'package:aptechka/core/widgets/design_icon.dart';
import 'package:aptechka/features/accounts/application/cloud_account_controller.dart';
import 'package:aptechka/features/demo/demo_mode.dart';
import 'package:aptechka/features/demo/demo_state.dart';
import 'package:aptechka/features/inventory/data/mdlp_drug_catalog_service.dart';
import 'package:aptechka/features/inventory/data/medicine_repository.dart';
import 'package:aptechka/features/inventory/data/package_photo_store.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';
import 'package:web/web.dart' as web;

/// Separate entry point. Never initialise the user's account, push, backups
/// or IndexedDB, even when both builds are hosted on the same origin.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final tab = _DemoTab();
  // A new navigation (including a link opened from another tab) starts
  // fresh even if the browser copied the opener's sessionStorage.
  final navigation = web.window.performance
      .getEntriesByType('navigation')
      .toDart
      .firstOrNull;
  if (navigation != null &&
      (navigation as web.PerformanceNavigationTiming).type == 'navigate') {
    tab.clear();
  }
  SharedPreferencesStorePlatform.instance = _TabPreferences(tab);
  final prefs = await SharedPreferences.getInstance();
  if (!prefs.containsKey(LocalMedicineRepository.guestKey)) {
    await LocalMedicineRepository(prefs).save(demoState(DateTime.now()));
  }
  DemoMode.current = DemoMode(
    restart: () {
      tab.clear();
      web.window.history.replaceState(null, '', web.window.location.pathname);
      web.window.location.reload();
    },
    openApp: () => web.window.location.assign('https://aptechkin-app.ru/'),
  );
  await preloadDesignIcons();
  runApp(
    ProviderScope(
      overrides: [
        accountApiProvider.overrideWithValue(null),
        packagePhotoStoreProvider.overrideWithValue(_TabPhotos(tab)),
      ],
      child: const AptechkaApp(),
    ),
  );
  warmUpDrugCatalog();
}

/// Only this tab's demo keys. Private browsing may disable storage, in
/// which case changes live in memory until a refresh.
class _DemoTab {
  static const _prefix = 'aptechkin.demo.v1.';
  final _memory = <String, String>{};
  web.Storage? _storage;

  _DemoTab() {
    try {
      _storage = web.window.sessionStorage;
    } catch (_) {
      // The browser blocks storage.
    }
  }

  Set<String> get keys {
    final storage = _storage;
    return {
      ..._memory.keys,
      if (storage != null)
        for (var i = 0; i < storage.length; i++)
          if (storage.key(i) case final String key when key.startsWith(_prefix))
            key.substring(_prefix.length),
    };
  }

  String? read(String key) => _memory[key] ?? _storage?.getItem('$_prefix$key');

  void write(String key, String value) {
    final storage = _storage;
    if (storage != null) {
      try {
        storage.setItem('$_prefix$key', value);
        _memory.remove(key);
        return;
      } catch (_) {
        // A large photo can exceed the tab quota.
        storage.removeItem('$_prefix$key');
      }
    }
    _memory[key] = value;
  }

  void remove(String key) {
    _memory.remove(key);
    _storage?.removeItem('$_prefix$key');
  }

  void clear() => keys.forEach(remove);
}

class _TabPreferences extends SharedPreferencesStorePlatform {
  _TabPreferences(this.tab);
  final _DemoTab tab;

  @override
  Future<Map<String, Object>> getAll() async => {
    for (final key in tab.keys.where((key) => key.startsWith('flutter.')))
      key: jsonDecode(tab.read(key)!) as Object,
  };

  @override
  Future<bool> setValue(String valueType, String key, Object value) async {
    tab.write(key, jsonEncode(value));
    return true;
  }

  @override
  Future<bool> remove(String key) async {
    tab.remove(key);
    return true;
  }

  @override
  Future<bool> clear() async {
    tab.keys.where((key) => key.startsWith('flutter.')).forEach(tab.remove);
    return true;
  }
}

class _TabPhotos implements PackagePhotoStore {
  _TabPhotos(this.tab);
  final _DemoTab tab;
  static const _prefix = 'photo.';

  @override
  Future<Uint8List?> read(String id) async {
    final value = tab.read('$_prefix$id');
    if (value != null) return base64Decode(value);
    final asset = demoPhotos[id];
    if (asset == null) return null;
    final data = await rootBundle.load('demo_photos/$asset.jpg');
    return Uint8List.sublistView(data);
  }

  @override
  Future<void> write(String id, Uint8List bytes) async =>
      tab.write('$_prefix$id', base64Encode(bytes));

  @override
  Future<void> delete(String id) async => tab.remove('$_prefix$id');

  @override
  Future<Set<String>> ids() async => {
    for (final key in tab.keys)
      if (key.startsWith(_prefix)) key.substring(_prefix.length),
  };
}
