import 'package:aptechka/core/design/design.dart';
import 'package:flutter/material.dart';

/// Two [FlatWheel]s over the white 40 pt plate of the Figma «Wheel»:
/// «Срок годности» (894:17670) month · year and «Дата вскрытия»
/// (1717:25258) day · month.
class WheelPair extends StatelessWidget {
  const WheelPair({
    required this.left,
    required this.right,
    this.separator,
    super.key,
  });
  final Widget left;
  final Widget right;

  /// Between the wheels on the plate: «:» of a time.
  final String? separator;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 200,
    child: Stack(
      alignment: Alignment.center,
      children: [
        Container(
          height: 40,
          decoration: BoxDecoration(
            color: context.palette.surfaceCard,
            borderRadius: BorderRadius.circular(AppRadius.sm),
          ),
        ),
        Row(
          children: [
            Expanded(child: left),
            Expanded(child: right),
          ],
        ),
        if (separator case final separator?)
          ExcludeSemantics(
            child: IgnorePointer(
              child: Text(
                separator,
                style: AppTypography.bodyLarge.copyWith(
                  color: context.palette.textPrimary,
                ),
              ),
            ),
          ),
      ],
    ),
  );
}

/// Figma «Wheel» (894:17670): a flat list of 40 pt rows that snaps to the
/// row on the white plate. The selected row is Body/Large, the next ones
/// Body/Medium at 60 % and 30 %. A tap on a row selects it.
class FlatWheel extends StatefulWidget {
  const FlatWheel({
    required this.count,
    required this.initial,
    required this.label,
    required this.onChanged,
    super.key,
  });
  final int count;
  final int initial;
  final String Function(int) label;
  final ValueChanged<int> onChanged;

  @override
  State<FlatWheel> createState() => FlatWheelState();
}

class FlatWheelState extends State<FlatWheel> {
  static const _extent = 40.0;
  late int _selected = widget.initial;
  late final _scroll = ScrollController(
    initialScrollOffset: widget.initial * _extent,
  );

  @override
  void didUpdateWidget(FlatWheel oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Fewer rows (a shorter month): keep the selection on the last one.
    if (_selected >= widget.count) {
      _selected = widget.count - 1;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        widget.onChanged(_selected);
        if (_scroll.hasClients) _scroll.jumpTo(_selected * _extent);
      });
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _select(int index) {
    if (index == _selected) return;
    setState(() => _selected = index);
    widget.onChanged(index);
  }

  void _snap() {
    final target = _selected * _extent;
    if (!_scroll.hasClients || (_scroll.offset - target).abs() < 0.5) return;
    // After the current gesture settles.
    Future.microtask(() {
      if (!mounted || !_scroll.hasClients) return;
      _scroll.animateTo(
        target,
        duration: const Duration(milliseconds: 150),
        curve: Curves.easeOut,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return NotificationListener<ScrollNotification>(
      onNotification: (notification) {
        if (notification is ScrollUpdateNotification) {
          _select(
            (_scroll.offset / _extent).round().clamp(0, widget.count - 1),
          );
        } else if (notification is ScrollEndNotification) {
          _snap();
        }
        return false;
      },
      child: ListView.builder(
        controller: _scroll,
        padding: const EdgeInsets.symmetric(vertical: _extent * 2),
        itemExtent: _extent,
        itemCount: widget.count,
        itemBuilder: (context, i) {
          final distance = (i - _selected).abs();
          final text = widget.label(i);
          return Semantics(
            button: true,
            selected: distance == 0,
            label: text,
            excludeSemantics: true,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () {
                _select(i);
                _scroll.animateTo(
                  i * _extent,
                  duration: const Duration(milliseconds: 150),
                  curve: Curves.easeOut,
                );
              },
              child: Center(
                child: distance == 0
                    ? Text(
                        text,
                        style: AppTypography.bodyLarge.copyWith(
                          color: palette.textPrimary,
                        ),
                      )
                    : Opacity(
                        opacity: distance == 1 ? 0.6 : 0.3,
                        child: Text(
                          text,
                          style: AppTypography.bodyMedium.copyWith(
                            color: palette.textSecondary,
                          ),
                        ),
                      ),
              ),
            ),
          );
        },
      ),
    );
  }
}
