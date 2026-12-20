import 'dart:async';

import 'package:aptechka/app/app.dart';
import 'package:aptechka/app/router.dart';
import 'package:aptechka/app/routes.dart';
import 'package:aptechka/features/inventory/data/drug_catalog_service.dart';
import 'package:aptechka/features/onboarding/data/onboarding_store.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../support/demo_state.dart';

class _Camera extends MobileScannerPlatform {
  final captures = StreamController<BarcodeCapture>.broadcast();
  bool active = false;
  Completer<void>? permission;

  @override
  Stream<BarcodeCapture> get barcodesStream => captures.stream;
  @override
  Stream<TorchState> get torchStateStream => const Stream.empty();
  @override
  Stream<double> get zoomScaleStateStream => const Stream.empty();
  @override
  Widget buildCameraView() => const SizedBox.expand();

  @override
  Future<MobileScannerViewAttributes> start(StartOptions startOptions) async {
    await permission?.future;
    active = true;
    return const MobileScannerViewAttributes(
      cameraDirection: CameraFacing.back,
      currentTorchMode: TorchState.off,
      size: Size(640, 480),
    );
  }

  @override
  Future<void> stop() async {
    active = false;
  }

  @override
  Future<void> dispose() => stop();
}

void main() {
  Future<_Camera> open(
    WidgetTester tester, {
    Completer<void>? permission,
  }) async {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    final original = MobileScannerPlatform.instance;
    final camera = _Camera()..permission = permission;
    MobileScannerPlatform.instance = camera;
    addTearDown(() async {
      MobileScannerPlatform.instance = original;
      await camera.captures.close();
    });
    SharedPreferences.setMockInitialValues(demoPreferences());
    await OnboardingStore.markCameraIntroShown();
    appRouter.go(AppRoutes.inventory);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          drugCatalogServiceProvider.overrideWithValue(
            const DemoDrugCatalogService(),
          ),
        ],
        child: const AptechkaApp(),
      ),
    );
    await tester.pumpAndSettle();
    appRouter.push(AppRoutes.scanner);
    await tester.pumpAndSettle();
    expect(find.byType(MobileScanner), findsOneWidget);
    return camera;
  }

  testWidgets('camera runs only while the scanner is visible and reading', (
    tester,
  ) async {
    final camera = await open(tester);
    expect(camera.active, isTrue);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump();
    expect(camera.active, isFalse);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(camera.active, isTrue);
    camera.captures.add(
      const BarcodeCapture(barcodes: [Barcode(rawValue: '4600000000001')]),
    );
    await tester.pumpAndSettle();
    expect(camera.active, isFalse);
    expect(find.byType(BottomSheet), findsOneWidget);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(camera.active, isFalse);
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    expect(camera.active, isTrue);
    appRouter.pop();
    await tester.pumpAndSettle();
    expect(camera.active, isFalse);
  });

  testWidgets('late permission cannot keep camera on under a different route', (
    tester,
  ) async {
    final permission = Completer<void>();
    final camera = await open(tester, permission: permission);
    appRouter.push(AppRoutes.medicineNew);
    await tester.pumpAndSettle();
    permission.complete();
    await tester.pumpAndSettle();
    expect(camera.active, isFalse);
    appRouter.pop();
    await tester.pumpAndSettle();
    expect(camera.active, isTrue);
    appRouter.pop();
    await tester.pumpAndSettle();
    expect(camera.active, isFalse);
  });
}
