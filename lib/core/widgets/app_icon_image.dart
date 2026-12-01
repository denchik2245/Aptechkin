import 'package:flutter/widgets.dart';

/// The app icon (mascot first-aid kit on blue) as drawn in Figma «push»
/// (684:931, 40 pt, radius 12) and «О приложении» (1161:25586, 72 pt,
/// radius 18). Same picture as the launcher icon.
class AppIconImage extends StatelessWidget {
  const AppIconImage({required this.size, required this.radius, super.key});

  final double size;
  final double radius;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(radius),
    child: Image.asset(
      'assets/brand/app-icon.png',
      width: size,
      height: size,
      fit: BoxFit.cover,
      excludeFromSemantics: true,
    ),
  );
}
