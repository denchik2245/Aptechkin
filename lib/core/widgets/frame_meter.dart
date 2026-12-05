import 'dart:async';

import 'package:aptechka/core/design/design.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

/// Frame counter for checking smoothness on a phone: open the web version
/// with `?fps=1`. Not in Figma, off unless asked for.
///
/// Shows, for the last second of motion (scroll, animation): frames per
/// second, the longest gap between frames and how long Flutter spent
/// building and drawing a frame. Frames come only while something moves,
/// so idle time is not counted.
bool get frameMeterRequested =>
    kIsWeb && Uri.base.queryParameters['fps'] == '1';

class FrameMeter extends StatefulWidget {
  const FrameMeter({required this.child, super.key});
  final Widget child;

  @override
  State<FrameMeter> createState() => _FrameMeterState();
}

class _FrameMeterState extends State<FrameMeter> {
  // Gaps longer than this are a pause, not a slow frame.
  static const _idleGap = Duration(milliseconds: 250);

  Duration? _lastFrame;
  final _gaps = <Duration>[];
  final _build = <Duration>[];
  final _raster = <Duration>[];
  Duration _window = Duration.zero;
  String _text = 'кадры: двиньте экран';
  bool _attached = true;
  Timer? _idle;

  @override
  void initState() {
    super.initState();
    SchedulerBinding.instance.addPersistentFrameCallback(_onFrame);
    SchedulerBinding.instance.addTimingsCallback(_onTimings);
  }

  @override
  void dispose() {
    _attached = false;
    _idle?.cancel();
    SchedulerBinding.instance.removeTimingsCallback(_onTimings);
    super.dispose();
  }

  void _onFrame(Duration stamp) {
    if (!_attached) return;
    final last = _lastFrame;
    _lastFrame = stamp;
    if (last == null) return;
    final gap = stamp - last;
    if (gap <= Duration.zero || gap > _idleGap) return;
    _gaps.add(gap);
    _window += gap;
    if (_window >= const Duration(seconds: 1)) _report();
    // Motion stopped: show a short swipe too, if it had enough frames.
    _idle?.cancel();
    _idle = Timer(_idleGap, () {
      if (_attached && _gaps.length >= 10) _report();
    });
  }

  void _onTimings(List<FrameTiming> timings) {
    for (final timing in timings) {
      _build.add(timing.buildDuration);
      _raster.add(timing.rasterDuration);
    }
  }

  static double _ms(Duration d) => d.inMicroseconds / 1000;

  static double _average(List<Duration> list) => list.isEmpty
      ? 0
      : list.fold<int>(0, (sum, d) => sum + d.inMicroseconds) /
            list.length /
            1000;

  static double _worst(List<Duration> list) => list.isEmpty
      ? 0
      : _ms(list.reduce((a, b) => a > b ? a : b));

  void _report() {
    final fps = _gaps.length / (_window.inMicroseconds / 1e6);
    final worstGap = _worst(_gaps);
    // Late frames: more than 1.5 of the usual 60 Hz frame (16.7 ms).
    final late = _gaps.where((gap) => _ms(gap) > 25).length;
    final text =
        '${fps.toStringAsFixed(0)} к/с · пропуски $late · '
        'худший ${worstGap.toStringAsFixed(0)} мс\n'
        'сборка ${_average(_build).toStringAsFixed(1)} '
        '(макс ${_worst(_build).toStringAsFixed(0)}) · '
        'отрисовка ${_average(_raster).toStringAsFixed(1)} '
        '(макс ${_worst(_raster).toStringAsFixed(0)}) мс';
    _gaps.clear();
    _build.clear();
    _raster.clear();
    _window = Duration.zero;
    // Outside the frame being measured, so the meter does not count itself.
    scheduleMicrotask(() {
      if (mounted && text != _text) setState(() => _text = text);
    });
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Stack(
      children: [
        widget.child,
        Positioned(
          left: 8,
          bottom: 4,
          child: IgnorePointer(
            child: RepaintBoundary(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: palette.textPrimary,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 3,
                  ),
                  child: Text(
                    _text,
                    style: AppTypography.caption.copyWith(
                      color: palette.textOnAccent,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
