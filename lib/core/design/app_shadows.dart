import 'package:aptechka/core/design/app_palette.dart';
import 'package:flutter/painting.dart';

/// Effect styles «shadow / …» of the Figma file. Colours come from the
/// palette (`shadow/*` variables), geometry from the styles.
///
/// Figma's blur is the CSS blur (two sigmas); Flutter's `blurRadius` maps to
/// sigma as `0.57735 * r + 0.5`, so [_blur] converts the Figma value.
abstract final class AppShadows {
  static double _blur(double figma) => (figma / 2 - 0.5) / 0.57735;

  /// «shadow / soft»: push, kit chip, cards over the background.
  static List<BoxShadow> soft(AppPalette p) => [
    BoxShadow(color: p.shadowSoft, offset: Offset(0, 8), blurRadius: _blur(24)),
  ];

  /// «shadow / strong»: toast.
  static List<BoxShadow> strong(AppPalette p) => [
    BoxShadow(
      color: p.shadowStrong,
      offset: Offset(0, 8),
      blurRadius: _blur(24),
    ),
  ];

  /// «shadow / lifted»: a card or row while it is dragged.
  static List<BoxShadow> lifted(AppPalette p) => [
    BoxShadow(
      color: p.shadowLifted,
      offset: Offset(0, 10),
      blurRadius: _blur(28),
    ),
  ];

  /// «shadow / control»: knob of a switch.
  static List<BoxShadow> control(AppPalette p) => [
    BoxShadow(
      color: p.shadowControl,
      offset: Offset(0, 2),
      blurRadius: _blur(6),
    ),
  ];

  /// «shadow / segment»: selected segment of a segmented control.
  static List<BoxShadow> segment(AppPalette p) => [
    BoxShadow(
      color: p.shadowSegment,
      offset: Offset(0, 2),
      blurRadius: _blur(6),
    ),
  ];
}
