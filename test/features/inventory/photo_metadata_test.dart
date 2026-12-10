import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:aptechka/features/inventory/domain/photo_metadata.dart';
import 'package:flutter_test/flutter_test.dart';

/// A 16×24 picture with the phone's model, GPS and rotation 6 («turn right»)
/// in EXIF, a comment or an author, and for JPEG — data after its end.
const _samples = {
  'jpeg':
      '/9j/4AAQSkZJRgABAQAAAQABAAD/4QDERXhpZgAATU0AKgAAAAgABAEPAAIAAAAMAAAA'
      'PgEQAAIAAAAMAAAASgESAAMAAAABAAYAAIglAAQAAAABAAAAVgAAAABTZWNyZXRNYWtl'
      'cgBTZWNyZXRNb2RlbAAABAABAAIAAAACTgAAAAACAAUAAAADAAAAjAADAAIAAAACRQAA'
      'AAAEAAUAAAADAAAApAAAAAAAAAA3AAAAAQAAAAkAAAABAAAAHgAAAAEAAAA9AAAAAQAA'
      'ABgAAAABAAAAAAAAAAH//gAPU2VjcmV0Q29tbWVudP/bAEMAFA4PEg8NFBIQEhcVFBge'
      'MiEeHBwePSwuJDJJQExLR0BGRVBac2JQVW1WRUZkiGVtd3uBgoFOYI2XjH2Wc36BfP/b'
      'AEMBFRcXHhoeOyEhO3xTRlN8fHx8fHx8fHx8fHx8fHx8fHx8fHx8fHx8fHx8fHx8fHx8'
      'fHx8fHx8fHx8fHx8fHx8fP/AABEIABgAEAMBIgACEQEDEQH/xAAfAAABBQEBAQEBAQAA'
      'AAAAAAAAAQIDBAUGBwgJCgv/xAC1EAACAQMDAgQDBQUEBAAAAX0BAgMABBEFEiExQQYT'
      'UWEHInEUMoGRoQgjQrHBFVLR8CQzYnKCCQoWFxgZGiUmJygpKjQ1Njc4OTpDREVGR0hJ'
      'SlNUVVZXWFlaY2RlZmdoaWpzdHV2d3h5eoOEhYaHiImKkpOUlZaXmJmaoqOkpaanqKmq'
      'srO0tba3uLm6wsPExcbHyMnK0tPU1dbX2Nna4eLj5OXm5+jp6vHy8/T19vf4+fr/xAAf'
      'AQADAQEBAQEBAQEBAAAAAAAAAQIDBAUGBwgJCgv/xAC1EQACAQIEBAMEBwUEBAABAncA'
      'AQIDEQQFITEGEkFRB2FxEyIygQgUQpGhscEJIzNS8BVictEKFiQ04SXxFxgZGiYnKCkq'
      'NTY3ODk6Q0RFRkdISUpTVFVWV1hZWmNkZWZnaGlqc3R1dnd4eXqCg4SFhoeIiYqSk5SV'
      'lpeYmZqio6Slpqeoqaqys7S1tre4ubrCw8TFxsfIycrS09TV1tfY2dri4+Tl5ufo6ery'
      '8/T19vf4+fr/2gAMAwEAAhEDEQA/AMsBu5H5U4Y7g/nSUVz878vuR7vs15/ewoooqCz/'
      '2VNlY3JldFZpZGVv',
  'progressive':
      '/9j/4AAQSkZJRgABAQAAAQABAAD/4QDERXhpZgAATU0AKgAAAAgABAEPAAIAAAAMAAAA'
      'PgEQAAIAAAAMAAAASgESAAMAAAABAAYAAIglAAQAAAABAAAAVgAAAABTZWNyZXRNYWtl'
      'cgBTZWNyZXRNb2RlbAAABAABAAIAAAACTgAAAAACAAUAAAADAAAAjAADAAIAAAACRQAA'
      'AAAEAAUAAAADAAAApAAAAAAAAAA3AAAAAQAAAAkAAAABAAAAHgAAAAEAAAA9AAAAAQAA'
      'ABgAAAABAAAAAAAAAAH//gAPU2VjcmV0Q29tbWVudP/bAEMAFA4PEg8NFBIQEhcVFBge'
      'MiEeHBwePSwuJDJJQExLR0BGRVBac2JQVW1WRUZkiGVtd3uBgoFOYI2XjH2Wc36BfP/b'
      'AEMBFRcXHhoeOyEhO3xTRlN8fHx8fHx8fHx8fHx8fHx8fHx8fHx8fHx8fHx8fHx8fHx8'
      'fHx8fHx8fHx8fHx8fHx8fP/CABEIABgAEAMBIgACEQEDEQH/xAAWAAEBAQAAAAAAAAAA'
      'AAAAAAAAAQT/xAAWAQEBAQAAAAAAAAAAAAAAAAACAwT/2gAMAwEAAhADEAAAActie4Cv'
      '/8QAFBABAAAAAAAAAAAAAAAAAAAAIP/aAAgBAQABBQJf/8QAFREBAQAAAAAAAAAAAAAA'
      'AAAAEBL/2gAIAQMBAT8Bk//EABURAQEAAAAAAAAAAAAAAAAAABAR/9oACAECAQE/Aaf/'
      'xAAUEAEAAAAAAAAAAAAAAAAAAAAg/9oACAEBAAY/Al//xAAVEAEBAAAAAAAAAAAAAAAA'
      'AAAgIf/aAAgBAQABPyGr/9oADAMBAAIAAwAAABA37//EABgRAAIDAAAAAAAAAAAAAAAA'
      'AAEQEWGR/9oACAEDAQE/EIXpX//EABgRAAIDAAAAAAAAAAAAAAAAAAEQEWGR/9oACAEC'
      'AQE/EJ1gX//EABkQAQACAwAAAAAAAAAAAAAAAAFBkQARIP/aAAgBAQABPxAJJWGpG+f/'
      '2VNlY3JldFZpZGVv',
  'png':
      'iVBORw0KGgoAAAANSUhEUgAAABAAAAAYCAIAAAB8wupbAAAAE3RFWHRBdXRob3IAU2Vj'
      'cmV0QXV0aG9yHJF3HwAAALxlWElmTU0AKgAAAAgABAEPAAIAAAAMAAAAPgEQAAIAAAAM'
      'AAAASgESAAMAAAABAAYAAIglAAQAAAABAAAAVgAAAABTZWNyZXRNYWtlcgBTZWNyZXRN'
      'b2RlbAAABAABAAIAAAACTgAAAAACAAUAAAADAAAAjAADAAIAAAACRQAAAAAEAAUAAAAD'
      'AAAApAAAAAAAAAA3AAAAAQAAAAkAAAABAAAAHgAAAAEAAAA9AAAAAQAAABgAAAABAAAA'
      'AAAAAAGJ/LbXAAAAKklEQVR4nGM8ISfHQApgIkk1ORoYGRj+M3AxEI8YB58fRjWMahjV'
      'QIEGAECEA8vQgs/GAAAAAElFTkSuQmCC',
  'webp':
      'UklGRiwBAABXRUJQVlA4WAoAAAAIAAAADwAAFwAAVlA4IEoAAABQAwCdASoQABgAPu1i'
      'qU2ppaOiMAgBMB2JYgC7Ef/3YACAsAD+6QIQXpbo2okGxo+laO+wkfpMn/rq+b1/37Dc'
      'vg3/1t4xPQAAAEVYSUa8AAAATU0AKgAAAAgABAEPAAIAAAAMAAAAPgEQAAIAAAAMAAAA'
      'SgESAAMAAAABAAYAAIglAAQAAAABAAAAVgAAAABTZWNyZXRNYWtlcgBTZWNyZXRNb2Rl'
      'bAAABAABAAIAAAACTgAAAAACAAUAAAADAAAAjAADAAIAAAACRQAAAAAEAAUAAAADAAAA'
      'pAAAAAAAAAA3AAAAAQAAAAkAAAABAAAAHgAAAAEAAAA9AAAAAQAAABgAAAABAAAAAAAA'
      'AAE=',
};

Future<ui.Image> _decode(Uint8List bytes) async =>
    (await (await ui.instantiateImageCodec(bytes)).getNextFrame()).image;

Future<Uint8List> _pixels(Uint8List bytes) async =>
    (await (await _decode(bytes)).toByteData())!.buffer.asUint8List();

void main() {
  for (final MapEntry(key: name, value: sample) in _samples.entries) {
    test(
      '$name: the place, the phone and notes go, the picture stays',
      () async {
        final bytes = base64Decode(sample);
        expect(latin1.decode(bytes), contains('Secret'));
        final clean = withoutPhotoMetadata(bytes);
        expect(latin1.decode(clean), isNot(contains('Secret')));
        expect(clean.length, lessThan(bytes.length));
        // Cleaning again changes nothing.
        expect(withoutPhotoMetadata(clean), clean);
        if (name == 'jpeg' || name == 'progressive') {
          // Still turned the right way, the same pixels.
          final (before, after) = (await _decode(bytes), await _decode(clean));
          expect((after.width, after.height), (24, 16));
          expect((after.width, after.height), (before.width, before.height));
          expect(await _pixels(clean), await _pixels(bytes));
        } else {
          expect((await _decode(clean)).width, isPositive);
        }
      },
    );
  }

  test('other files and broken photos are refused', () {
    final jpeg = base64Decode(_samples['jpeg']!);
    for (final bytes in [
      Uint8List(0),
      Uint8List.fromList(utf8.encode('GIF89a and the rest of the file')),
      Uint8List.sublistView(jpeg, 0, jpeg.length ~/ 2),
    ]) {
      expect(() => withoutPhotoMetadata(bytes), throwsFormatException);
    }
  });
}
