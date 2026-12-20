import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:web/web.dart' as web;

/// mobile_scanner renders its active stream in a Flutter platform view.
web.HTMLVideoElement _preview() {
  final videos = web.document.querySelectorAll('flt-platform-view video');
  for (var i = 0; i < videos.length; i++) {
    final video = videos.item(i) as web.HTMLVideoElement;
    if (video.srcObject.isA<web.MediaStream>() &&
        !video.paused &&
        video.videoWidth > 0) {
      return video;
    }
  }
  throw StateError('Camera preview unavailable');
}

Future<void> setWebTorch(bool enabled) async {
  final stream = _preview().srcObject as web.MediaStream;
  final track = stream.getVideoTracks().toDart.first;
  final caps = track.getCapabilities();
  if (!caps.has('torch')) throw UnsupportedError('Torch unavailable');
  final constraints = track.getConstraints()
    ..torch = enabled.toJS
    ..advanced = [web.MediaTrackConstraintSet(torch: enabled.toJS)].toJS;
  await track.applyConstraints(constraints).toDart;
  final settings = track.getSettings();
  if (settings.has('torch') && settings.torch != enabled) {
    throw StateError('Torch unchanged');
  }
}
