import 'dart:typed_data';

/// [bytes] without what a camera writes next to the picture: the place and
/// time, the phone's model, the thumbnail, comments, a video appended to a
/// «live» photo. Only the rotation stays — without it the photo would lie
/// on its side. The picture itself is not touched.
///
/// Photos of packages go to the server and to the members of a shared kit
/// (`web/legal/privacy.html`, section 3), and the Android picker copies all
/// of this into the reduced photo. Throws [FormatException] for anything
/// that is not a JPEG, PNG or WebP: such a file is not kept.
Uint8List withoutPhotoMetadata(Uint8List bytes) {
  try {
    if (_starts(bytes, const [0xFF, 0xD8])) return _jpeg(bytes);
    if (_starts(bytes, _pngSignature)) return _png(bytes);
    if (bytes.length > 12 &&
        _ascii(bytes, 0) == 'RIFF' &&
        _ascii(bytes, 8) == 'WEBP') {
      return _webp(bytes);
    }
  } on RangeError {
    throw const FormatException('The photo is cut off');
  }
  throw const FormatException('Not a JPEG, PNG or WebP');
}

const _pngSignature = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A];

bool _starts(Uint8List bytes, List<int> prefix) {
  if (bytes.length < prefix.length) return false;
  for (var i = 0; i < prefix.length; i++) {
    if (bytes[i] != prefix[i]) return false;
  }
  return true;
}

String _ascii(Uint8List bytes, int at) =>
    String.fromCharCodes(Uint8List.sublistView(bytes, at, at + 4));

Uint8List _jpeg(Uint8List bytes) {
  final data = ByteData.sublistView(bytes);
  final body = BytesBuilder();
  int? orientation;
  var at = 2;
  while (true) {
    if (bytes[at] != 0xFF) throw const FormatException('Broken JPEG');
    // Fill bytes before a marker are allowed.
    while (bytes[at + 1] == 0xFF) {
      at++;
    }
    final marker = bytes[at + 1];
    if (marker == 0xD9) break;
    final end = at + 2 + data.getUint16(at + 2);
    final segment = Uint8List.sublistView(bytes, at, end);
    at = end;
    // APP1 is EXIF and XMP, APP13 — captions, COM (FE) — comments. Of the
    // application segments stay JFIF (APP0), the colour profile (APP2
    // «ICC_PROFILE», not the list of appended pictures «MPF») and Adobe's
    // colour transform (APP14): they change how the picture looks.
    if (marker == 0xE1) {
      orientation ??= _orientation(segment);
      continue;
    }
    final keep = switch (marker) {
      0xE0 => segment.length > 8 && _ascii(segment, 4) == 'JFIF',
      0xE2 => segment.length > 8 && _ascii(segment, 4) == 'ICC_',
      0xEE => true,
      0xFE => false,
      >= 0xE0 && <= 0xEF => false,
      _ => true,
    };
    if (keep) body.add(segment);
    if (marker != 0xDA) continue;
    // The picture itself: up to the next real marker (a progressive JPEG
    // has several scans). FF 00 is a byte FF, FF D0–D7 are restarts.
    final start = at;
    while (bytes[at] != 0xFF ||
        bytes[at + 1] == 0 ||
        bytes[at + 1] == 0xFF ||
        (bytes[at + 1] >= 0xD0 && bytes[at + 1] <= 0xD7)) {
      at++;
    }
    body.add(Uint8List.sublistView(bytes, start, at));
  }
  // What follows the end marker (a video, other pictures) is left out.
  return (BytesBuilder()
        ..add(const [0xFF, 0xD8])
        ..add(_rotation(orientation ?? 1))
        ..add(body.takeBytes())
        ..add(const [0xFF, 0xD9]))
      .takeBytes();
}

/// EXIF tag 0x0112 of an APP1 segment; `null` — not EXIF or no such tag.
int? _orientation(Uint8List segment) {
  if (segment.length < 18 || _ascii(segment, 4) != 'Exif') return null;
  try {
    final tiff = ByteData.sublistView(segment, 10);
    final endian = tiff.getUint16(0) == 0x4949 ? Endian.little : Endian.big;
    final directory = tiff.getUint32(4, endian);
    final count = tiff.getUint16(directory, endian);
    for (var i = 0; i < count; i++) {
      final entry = directory + 2 + i * 12;
      if (tiff.getUint16(entry, endian) != 0x0112) continue;
      final value = tiff.getUint16(entry + 8, endian);
      return value >= 1 && value <= 8 ? value : null;
    }
  } on RangeError {
    // Broken EXIF: the photo is shown as it lies.
  }
  return null;
}

/// An EXIF segment with nothing but the rotation.
List<int> _rotation(int orientation) => orientation == 1
    ? const []
    : [
        0xFF, 0xE1, 0x00, 0x22, // APP1, 34 bytes
        0x45, 0x78, 0x69, 0x66, 0x00, 0x00, // «Exif»
        0x4D, 0x4D, 0x00, 0x2A, 0x00, 0x00, 0x00, 0x08, // big-endian TIFF
        0x00, 0x01, // one tag
        0x01, 0x12, 0x00, 0x03, 0x00, 0x00, 0x00, 0x01,
        0x00, orientation, 0x00, 0x00,
        0x00, 0x00, 0x00, 0x00, // no next directory
      ];

Uint8List _png(Uint8List bytes) {
  const metadata = {'eXIf', 'tEXt', 'zTXt', 'iTXt', 'tIME'};
  final data = ByteData.sublistView(bytes);
  final result = BytesBuilder()..add(_pngSignature);
  var at = _pngSignature.length;
  while (true) {
    final end = at + 12 + data.getUint32(at);
    final type = _ascii(bytes, at + 4);
    final chunk = Uint8List.sublistView(bytes, at, end);
    if (!metadata.contains(type)) result.add(chunk);
    if (type == 'IEND') return result.takeBytes();
    at = end;
  }
}

Uint8List _webp(Uint8List bytes) {
  final data = ByteData.sublistView(bytes);
  final end = 8 + data.getUint32(4, Endian.little);
  final chunks = BytesBuilder();
  var at = 12;
  while (at + 8 <= end) {
    final size = data.getUint32(at + 4, Endian.little);
    final next = at + 8 + size + (size & 1);
    final type = _ascii(bytes, at);
    final chunk = Uint8List.fromList(Uint8List.sublistView(bytes, at, next));
    // The header says which chunks follow: EXIF is bit 3, XMP — bit 2.
    if (type == 'VP8X') chunk[8] &= ~0x0C;
    if (type != 'EXIF' && type != 'XMP ') chunks.add(chunk);
    at = next;
  }
  final body = chunks.takeBytes();
  final header = ByteData(12)
    ..setUint32(0, 0x52494646) // RIFF
    ..setUint32(4, body.length + 4, Endian.little)
    ..setUint32(8, 0x57454250); // WEBP
  return (BytesBuilder()
        ..add(header.buffer.asUint8List())
        ..add(body))
      .takeBytes();
}
