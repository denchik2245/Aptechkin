import 'dart:io';

import 'package:aptechka/core/design/design.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// The Manrope files in `assets/fonts/` — version 4.505 from
/// github.com/googlefonts/manrope, the one Figma uses. Flutter (Skia) picks
/// a face by width class first and weight second, so all files must share
/// `usWidthClass`: in the old 1.200 files only Bold had 5 and the rest 4, and
/// every 400–800 text was drawn with Bold.
const _weights = {
  'regular': 400,
  'medium': 500,
  'semibold': 600,
  'bold': 700,
  'extrabold': 800,
};

Uint8List _font(String name) =>
    File('assets/fonts/manrope-$name.ttf').readAsBytesSync();

/// `usWeightClass` and `usWidthClass` from the OS/2 table.
(int, int) _os2(Uint8List bytes) {
  final data = ByteData.sublistView(bytes);
  final tables = data.getUint16(4);
  for (var i = 0; i < tables; i++) {
    final record = 12 + 16 * i;
    final tag = String.fromCharCodes(bytes.sublist(record, record + 4));
    if (tag == 'OS/2') {
      final offset = data.getUint32(record + 8);
      return (data.getUint16(offset + 4), data.getUint16(offset + 6));
    }
  }
  throw StateError('no OS/2 table');
}

void main() {
  test('every Manrope file has its weight and the normal width class', () {
    for (final MapEntry(key: name, value: weight) in _weights.entries) {
      expect(_os2(_font(name)), (weight, 5), reason: name);
    }
  });

  test('each FontWeight draws its own Manrope file', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final loader = FontLoader(AppTypography.family);
    for (final name in _weights.keys) {
      loader.addFont(Future.value(ByteData.sublistView(_font(name))));
    }
    await loader.load();
    double width(FontWeight weight) {
      final painter = TextPainter(
        text: TextSpan(
          text: 'Приём — вкл. · сводка — вс, 10:00',
          style: TextStyle(
            fontFamily: AppTypography.family,
            fontSize: 14,
            fontWeight: weight,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      return painter.width;
    }

    final widths = [
      for (final weight in _weights.values)
        width(FontWeight.values[weight ~/ 100 - 1]),
    ];
    // Heavier Manrope is wider: five different, growing widths.
    for (var i = 1; i < widths.length; i++) {
      expect(widths[i], greaterThan(widths[i - 1]));
    }
    // Hug widths of Body/Paragraph values in Figma (1155:23863, 1155:23886):
    // the same Manrope version as the mock-ups.
    final paragraph = AppTypography.paragraph.copyWith(
      fontFamily: AppTypography.family,
    );
    double hug(String text) => (TextPainter(
      text: TextSpan(text: text, style: paragraph),
      textDirection: TextDirection.ltr,
    )..layout()).width;
    expect(hug('Не делали'), closeTo(79, 1));
    expect(hug('Как на телефоне'), closeTo(127, 1));
  });
}
