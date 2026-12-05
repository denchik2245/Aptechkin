import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

/// The frosted pill under the tab bar and the round 44 buttons.
///
/// In the web version there is no blur: the browser redraws a
/// `BackdropFilter` on every frame of scrolling under it, and on iPhone
/// (Safari, WebGL) the tab bar and two or three buttons over a list made
/// scrolling stutter. The gradient is then opaque — the Figma colours laid
/// over the app background — so it looks the same over the plain background.
class GlassSurface extends StatelessWidget {
  const GlassSurface({required this.child, super.key, this.blur = !kIsWeb});
  final Widget child;

  /// Blur what is behind. Off in the web version (see the class comment).
  final bool blur;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final colors = dark
        ? blur
              ? const [Color(0xB3424350), Color(0xE6242531)]
              : const [Color(0xFF3A3B48), Color(0xFF262733)]
        : blur
        ? const [Color(0x99E0E3EB), Color(0xD9F8F9FF)]
        // 0x99E0E3EB and 0xD9F8F9FF over the background 0xFFEAEEF7.
        : const [Color(0xFFE4E7F0), Color(0xFFF6F7FE)];
    Widget surface = DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(100),
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: colors,
        ),
        border: Border.all(
          color: dark
              ? const Color(0xFF515260)
              : Colors.white.withValues(alpha: 0.95),
          width: 1,
        ),
      ),
      child: child,
    );
    if (blur) {
      surface = ClipRRect(
        borderRadius: BorderRadius.circular(100),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
          child: surface,
        ),
      );
    }
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(100),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: dark ? 0.16 : 0.04),
            blurRadius: 15,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: surface,
    );
  }
}
