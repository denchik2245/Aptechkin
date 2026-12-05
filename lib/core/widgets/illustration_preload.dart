import 'dart:async';

import 'package:flutter/painting.dart';
import 'package:flutter/services.dart';

/// Decodes the images under [folder] into Flutter's image cache before the
/// first frame, so the onboarding heroes appear whole instead of a blank
/// card for a moment (the web version on iPhone, 2026-12-02). Gives up
/// after [timeout].
///
/// Only what the first screens show: a decoded 1032 px image takes about
/// 4 MB, and all twelve (~50 MB) stayed in memory, which an iPhone browser
/// tab can ill afford. Other screens load their images as they open.
Future<void> preloadIllustrations({
  String folder = 'assets/illustrations/onboarding/',
  Duration timeout = const Duration(seconds: 4),
}) async {
  try {
    final manifest = await AssetManifest.loadFromAssetBundle(rootBundle);
    final paths = [
      for (final path in manifest.listAssets())
        if (path.startsWith(folder)) path,
    ];
    await Future.wait([
      for (final path in paths) _resolve(AssetImage(path)),
    ]).timeout(timeout);
  } catch (_) {
    // Slow network: the images load on their screens as before.
  }
}

/// The same cache key as `Image.asset(path)`: the root bundle and the
/// asset's own scale.
Future<void> _resolve(ImageProvider provider) {
  final done = Completer<void>();
  final stream = provider.resolve(ImageConfiguration.empty);
  late final ImageStreamListener listener;
  listener = ImageStreamListener(
    (_, _) {
      if (!done.isCompleted) done.complete();
      stream.removeListener(listener);
    },
    onError: (_, _) {
      if (!done.isCompleted) done.complete();
      stream.removeListener(listener);
    },
  );
  stream.addListener(listener);
  return done.future;
}
