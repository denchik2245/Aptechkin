import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:vector_graphics/vector_graphics.dart';

/// Original icons exported from the app's Figma file. The SVG files are
/// compiled at build time (`vector_graphics_compiler` in `pubspec.yaml`),
/// so the app only decodes a small binary instead of parsing SVG.
class DesignIcon extends StatelessWidget {
  const DesignIcon(
    this.name, {
    this.size = 24,
    this.width,
    this.height,
    this.color,
    super.key,
  });

  final String name;
  final double size;
  final double? width;
  final double? height;
  final Color? color;

  @override
  Widget build(BuildContext context) => SvgPicture(
    _IconLoader('assets/icons/figma/$name.svg'),
    width: width ?? size,
    height: height ?? size,
    colorFilter: color == null
        ? null
        : ColorFilter.mode(color!, BlendMode.srcIn),
  );
}

/// A compiled icon from the root bundle, kept in the flutter_svg cache: a
/// cached icon is ready in the same frame ([SynchronousFuture]), with no
/// blank moment while the file loads.
class _IconLoader extends AssetBytesLoader {
  const _IconLoader(super.assetName);

  @override
  Future<ByteData> loadBytes(BuildContext? context) =>
      svg.cache.putIfAbsent(this, () => rootBundle.load(assetName));

  @override
  bool operator ==(Object other) =>
      other is _IconLoader && other.assetName == assetName;

  @override
  int get hashCode => Object.hash(_IconLoader, assetName);
}

/// Downloads every `assets/icons/figma/` icon into the cache before the
/// first frame, so screens do not appear without icons and fill them in a
/// moment later (the web version on iPhone, 2026-12-02). Only bytes: the
/// icons are compiled, nothing is parsed. Gives up after [timeout]: the
/// icons then load as before, one by one.
Future<void> preloadDesignIcons({
  Duration timeout = const Duration(seconds: 4),
}) async {
  try {
    final manifest = await AssetManifest.loadFromAssetBundle(rootBundle);
    final paths = [
      for (final path in manifest.listAssets())
        if (path.startsWith('assets/icons/figma/') && path.endsWith('.svg'))
          path,
    ];
    // All of them fit: 180 icons today, the default limit is 100.
    if (svg.cache.maximumSize < paths.length + 64) {
      svg.cache.maximumSize = paths.length + 64;
    }
    await Future.wait([
      for (final path in paths) _IconLoader(path).loadBytes(null),
    ]).timeout(timeout);
  } catch (_) {
    // A slow network or a missing manifest: icons load on demand.
  }
}
