import 'dart:convert';
import 'dart:typed_data';

import 'package:aptechka/app/app.dart';
import 'package:aptechka/app/router.dart';
import 'package:aptechka/app/routes.dart';
import 'package:aptechka/features/accounts/application/cloud_account_controller.dart';
import 'package:aptechka/features/accounts/data/session_store.dart';
import 'package:aptechka/features/accounts/domain/cloud_sync.dart';
import 'package:aptechka/features/inventory/application/medicine_controller.dart';
import 'package:aptechka/features/inventory/data/package_photo_store.dart';
import 'package:aptechka/features/inventory/presentation/package_photo_picker.dart';
import 'package:aptechka/features/medicines/domain/medicine.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../support/demo_state.dart';
import '../../support/fake_account_server.dart';
import 'package_form_helpers.dart';

/// 1×1 PNG.
final pixel = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
);

void main() {
  late PackagePhotoStore store;
  late FakeAccountServer server;
  Uint8List? picked;

  setUp(() {
    store = PackagePhotoStore.memory();
    picked = pixel;
    server = FakeAccountServer()
      ..name = 'Анна'
      ..cloudEnabled = true;
  });

  Future<ProviderContainer> openApp(
    WidgetTester tester,
    String location, {
    bool signedIn = false,
  }) async {
    tester.view.physicalSize = const Size(390, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final state = adoptKits(demoAppState(), {'home'}, 'a1');
    SharedPreferences.setMockInitialValues({
      'aptechka_state_v1': jsonEncode(state.toJson()),
    });
    final sessions = MemorySessionStore();
    if (signedIn) {
      server.sessionValid = true;
      await sessions.write(
        const StoredSession(token: 'token-1', csrf: 'csrf-1'),
      );
    }
    final container = ProviderContainer(
      overrides: [
        packagePhotoStoreProvider.overrideWithValue(store),
        photoSourceProvider.overrideWithValue((_) async => picked),
        accountApiProvider.overrideWithValue(
          apiFor(server, sessions: sessions),
        ),
      ],
    );
    addTearDown(container.dispose);
    await container.read(appControllerProvider.future);
    appRouter.go(location);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const AptechkaApp(),
      ),
    );
    await tester.pumpAndSettle();
    return container;
  }

  /// Closes the app inside the test, so the polling timers stop.
  Future<void> close(WidgetTester tester, ProviderContainer container) async {
    await tester.pump(const Duration(seconds: 9));
    await tester.pumpWidget(const SizedBox());
    container.dispose();
    await tester.pump(const Duration(seconds: 1));
  }

  Future<void> tapText(WidgetTester tester, String text) async {
    final finder = find.text(text).last;
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Medicine package(ProviderContainer container) => container
      .read(appControllerProvider)
      .requireValue
      .medicines
      .firstWhere((item) => item.id == 'saline-demo');

  testWidgets('a photo is added on the card, sent once, replaced and deleted', (
    tester,
  ) async {
    final container = await openApp(
      tester,
      AppRoutes.medicine('saline-demo'),
      signedIn: true,
    );
    await tapText(tester, 'Добавить фото');
    await tapText(tester, 'Сфотографировать');
    final first = package(container).photoId!;
    expect(package(container).photoAt, isNotNull);
    expect(await store.read(first), pixel);
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(server.photos.keys, [first]);

    await tester.tap(find.bySemanticsLabel('Открыть фото'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Фото от '), findsOneWidget);
    await tapText(tester, 'Заменить');
    await tapText(tester, 'Выбрать из галереи');
    final second = package(container).photoId!;
    expect(second, isNot(first));
    expect(await store.read(first), isNull);
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(server.photos.keys, [second]);

    await tester.tap(find.bySemanticsLabel('Открыть фото'));
    await tester.pumpAndSettle();
    await tapText(tester, 'Удалить');
    expect(find.text('Удалить фото?'), findsOneWidget);
    await tapText(tester, 'Удалить');
    expect(package(container).photoId, isNull);
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(server.photos, isEmpty);
    expect(find.text('Добавить фото'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await close(tester, container);
  });

  testWidgets('scan photo and single-dose stock survive saving and reopening', (
    tester,
  ) async {
    final container = await openApp(tester, AppRoutes.inventory);
    appRouter.push<bool>('${AppRoutes.medicineNew}?code=04600000000099');
    await tester.pumpAndSettle();
    final form = PackageFormDriver(tester);
    await form.enter('drug-name-input', 'Гилан');
    await form.chooseForm('Капли');
    await form.tap(find.text('По штукам'));
    await form.plus(2);
    await form.expiryLater();
    expect(find.text('Сфотографировать'), findsNothing);
    await form.tap(find.byKey(const ValueKey('package-save')));
    expect(find.text('Пропустить'), findsOneWidget);
    await tester.tapAt(const Offset(15, 20));
    await tester.pumpAndSettle();
    expect(find.text('Сфотографировать'), findsNothing);
    expect(await form.quantity(), '2 шт.');
    expect(
      container
          .read(appControllerProvider)
          .requireValue
          .medicines
          .where((item) => item.name == 'Гилан'),
      isEmpty,
    );
    await form.tap(find.byKey(const ValueKey('package-save')));
    await form.tapInSheet('Сфотографировать');
    await tester.pump(const Duration(seconds: 9));
    await tester.pumpAndSettle();
    final saved = container
        .read(appControllerProvider)
        .requireValue
        .medicines
        .singleWhere((item) => item.name == 'Гилан');
    expect(await store.read(saved.photoId!), pixel);
    appRouter.push<void>(AppRoutes.medicineEdit(saved.id));
    await tester.pumpAndSettle();
    expect(await form.quantity(), '2 шт.');
    await close(tester, container);
  });

  testWidgets('a photo in the form is kept only on «Сохранить»', (
    tester,
  ) async {
    final container = await openApp(
      tester,
      AppRoutes.medicineEdit('saline-demo'),
    );
    await tapText(tester, 'Фото упаковки');
    await tapText(tester, 'Выбрать из галереи');
    expect(find.text('Своё фото'), findsOneWidget);
    expect(package(container).photoId, isNull);
    await tapText(tester, 'Сохранить изменения');
    expect(await store.read(package(container).photoId!), pixel);
    // Signed out: nothing goes to the server.
    expect(server.photos, isEmpty);
    await tester.pumpAndSettle();
    await close(tester, container);
  });

  testWidgets('a photo taken on another phone is downloaded and kept', (
    tester,
  ) async {
    const id = '0f8fad5b-d9cb-469f-a165-70867728950e';
    server.photos[id] = base64Encode(pixel);
    final container = await openApp(tester, AppRoutes.kits, signedIn: true);
    await container
        .read(appControllerProvider.notifier)
        .setPackagePhoto('saline-demo', id);
    appRouter.go(AppRoutes.inventory);
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(await store.read(id), pixel);
    await close(tester, container);
  });

  testWidgets('photos no package shows leave the phone on start', (
    tester,
  ) async {
    const lost = '1f8fad5b-d9cb-469f-a165-70867728950e';
    await store.write(lost, pixel);
    final container = await openApp(tester, AppRoutes.kits);
    expect(await store.ids(), isEmpty);
    await close(tester, container);
  });

  test('old packages have no photo; a new one survives the round trip', () {
    final package = demoAppState().medicines.first;
    final json = package.toJson()
      ..remove('photoId')
      ..remove('photoAt');
    expect(Medicine.fromJson(json).photoId, isNull);
    final taken = package.copyWith(
      photoId: 'p',
      photoAt: DateTime(2026, 7, 12),
    );
    expect(Medicine.fromJson(taken.toJson()).photoAt, DateTime(2026, 7, 12));
    expect(taken.copyWith(clearPhoto: true).photoId, isNull);
  });
}
