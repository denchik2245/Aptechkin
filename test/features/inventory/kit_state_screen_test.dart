import 'package:aptechka/app/app.dart';
import 'package:aptechka/app/router.dart';
import 'package:aptechka/app/routes.dart';
import 'package:aptechka/features/inventory/application/medicine_controller.dart';
import 'package:aptechka/features/inventory/presentation/kit_state_screen.dart';
import 'package:aptechka/features/inventory/presentation/widgets/package_card.dart';
import 'package:aptechka/features/medicines/domain/medicine_purpose.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../support/demo_state.dart';

void main() {
  Future<ProviderContainer> pumpApp(
    WidgetTester tester,
    String path, {
    Size size = const Size(390, 844),
    double textScale = 1,
  }) async {
    SharedPreferences.setMockInitialValues(demoPreferences());
    final container = ProviderContainer();
    addTearDown(container.dispose);
    await container.read(appControllerProvider.future);
    final controller = container.read(appControllerProvider.notifier);
    // The phone's text size (iOS «Размер текста»).
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    // Demo «Дом»: usable ibuprofen and drops, expired ibuprofen → enough;
    // loratadine in «Дом» and «Аптечка мамы» → low.
    await controller.setPurposes('ibuprofen-demo', [MedicinePurpose.fever]);
    await controller.setPurposes('ibuprofen-old-demo', [MedicinePurpose.fever]);
    await controller.setPurposes('drops-demo', [MedicinePurpose.headache]);
    final loratadine = container
        .read(appControllerProvider)
        .requireValue
        .medicines
        .where((item) => item.name == 'Лоратадин');
    for (final item in loratadine) {
      await controller.setPurposes(item.id, [MedicinePurpose.allergy]);
    }
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    appRouter.go(AppRoutes.inventory);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const AptechkaApp(),
      ),
    );
    await tester.pumpAndSettle();
    if (path != AppRoutes.inventory) {
      appRouter.push(path);
      await tester.pumpAndSettle();
    }
    return container;
  }

  testWidgets('kit menu opens «Что есть от…»', (tester) async {
    await pumpApp(tester, AppRoutes.inventory);
    await tester.tap(find.byTooltip('Меню аптечки'));
    await tester.pumpAndSettle();
    expect(find.text('Что есть от…'), findsOneWidget);
    expect(find.text('Всё в порядке'), findsOneWidget);
    await tester.tap(find.text('Что есть от…'));
    await tester.pumpAndSettle();
    expect(find.byType(KitStateScreen), findsOneWidget);
  });

  testWidgets('groups, a low category and an empty one', (tester) async {
    final container = await pumpApp(tester, AppRoutes.kitState('home'));
    expect(find.text('Аптечка «Дом»'), findsOneWidget);
    expect(
      find.text('По вашим отметкам «Для чего», срокам и остатку'),
      findsOneWidget,
    );
    expect(find.text('Есть'), findsOneWidget);
    expect(find.text('Ибупрофен · 14 таблеток'), findsOneWidget);
    expect(find.text('Нет в «Доме»'), findsOneWidget);

    final loratadine = container
        .read(appControllerProvider)
        .requireValue
        .medicines
        .firstWhere(
          (item) => item.name == 'Лоратадин' && item.pharmacyId == 'home',
        );
    await container
        .read(appControllerProvider.notifier)
        .setQuantity(loratadine.id, 1);
    await tester.pumpAndSettle();
    expect(find.text('Требуют внимания'), findsOneWidget);
    expect(find.text('Лоратадин — 1 таблетка'), findsOneWidget);

    await tester.tap(find.text('Аллергия'));
    await tester.pumpAndSettle();
    expect(find.text('Осталось мало'), findsOneWidget);
    expect(
      find.text(
        'Лоратадин — 1 таблетка. Ещё есть в аптечке «Аптечка мамы» — '
        'кухонный шкаф',
      ),
      findsOneWidget,
    );
    expect(find.text('Аптечка мамы · Кухонный шкаф'), findsOneWidget);
    expect(find.byType(PackageCard), findsNWidgets(2));
    expect(find.text('Добавить лекарство'), findsOneWidget);

    appRouter.pop();
    await tester.pumpAndSettle();
    appRouter.push(AppRoutes.kitStateCategory('home', 'stomach'));
    await tester.pumpAndSettle();
    expect(find.text('Нет лекарств для живота'), findsOneWidget);
    expect(find.textContaining('с отметкой «Живот»'), findsOneWidget);
  });

  testWidgets('expired category offers «Убрать …»', (tester) async {
    final container = await pumpApp(tester, AppRoutes.inventory);
    final controller = container.read(appControllerProvider.notifier);
    await controller.setPurposes('ibuprofen-demo', const []);
    await controller.setPurposes('drops-demo', const []);
    appRouter.push(AppRoutes.kitStateCategory('home', 'fever'));
    await tester.pumpAndSettle();
    expect(find.text('Срок истёк'), findsOneWidget);
    await tester.tap(find.text('Убрать Ибупрофен'));
    await tester.pumpAndSettle();
    expect(find.text('Ибупрофен убран из аптечки'), findsOneWidget);
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();
  });

  testWidgets('low stock banner only says to buy (875:13118)', (tester) async {
    final container = await pumpApp(tester, AppRoutes.inventory);
    await container
        .read(appControllerProvider.notifier)
        .setQuantity('ibuprofen-demo', 1);
    appRouter.push(AppRoutes.medicine('ibuprofen-demo'));
    await tester.pumpAndSettle();
    expect(find.text('Осталось 1 таблетка'), findsOneWidget);
    expect(find.text('Пора купить новую упаковку'), findsOneWidget);
    expect(find.text('Что есть от…'), findsNothing);
  });

  testWidgets('narrow screen and large text do not overflow', (tester) async {
    await pumpApp(
      tester,
      AppRoutes.kitState('home'),
      size: const Size(320, 640),
      textScale: 1.3,
    );
    expect(tester.takeException(), isNull);
    appRouter.push(AppRoutes.kitStateCategory('home', 'fever'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    appRouter.push(AppRoutes.kitStateCategory('home', 'stomach'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
