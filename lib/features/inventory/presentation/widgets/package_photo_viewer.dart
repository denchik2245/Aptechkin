import 'package:aptechka/core/design/design.dart';
import 'package:aptechka/core/utils/drug_text.dart';
import 'package:aptechka/core/widgets/design_icon.dart';
import 'package:flutter/material.dart';

/// Figma «Фото / Во весь экран» (879:14917): black backdrop, the close
/// button on the left and the name with the photo's caption in the middle,
/// the photo across the whole width. «Заменить» / «Удалить» at the bottom
/// belong to the person's own photo in a kit they may change; a catalog
/// photo is only shown, its [caption] names the source. Both close the
/// viewer once they are done (the callbacks answer `true`).
Future<void> showPackagePhoto(
  BuildContext context, {
  required ImageProvider image,
  required String name,
  required String caption,
  String? semanticLabel,
  Future<bool> Function(BuildContext context)? onReplace,
  Future<bool> Function(BuildContext context)? onDelete,
}) => Navigator.of(context, rootNavigator: true).push(
  PageRouteBuilder<void>(
    opaque: true,
    fullscreenDialog: true,
    pageBuilder: (_, _, _) => _PhotoViewer(
      image: image,
      name: name,
      caption: caption,
      semanticLabel: semanticLabel,
      onReplace: onReplace,
      onDelete: onDelete,
    ),
    transitionsBuilder: (_, animation, _, child) =>
        FadeTransition(opacity: animation, child: child),
  ),
);

class _PhotoViewer extends StatelessWidget {
  const _PhotoViewer({
    required this.image,
    required this.name,
    required this.caption,
    this.semanticLabel,
    this.onReplace,
    this.onDelete,
  });

  final ImageProvider image;
  final String name;
  final String caption;

  /// «Фото упаковки …» when null.
  final String? semanticLabel;
  final Future<bool> Function(BuildContext context)? onReplace;
  final Future<bool> Function(BuildContext context)? onDelete;

  Future<void> _run(
    BuildContext context,
    Future<bool> Function(BuildContext context) action,
  ) async {
    final done = await action(context);
    if (done && context.mounted) Navigator.of(context).pop();
  }

  Widget _action(
    BuildContext context,
    String label,
    Color color,
    Future<bool> Function(BuildContext context) action,
  ) => Semantics(
    button: true,
    child: InkWell(
      onTap: () => _run(context, action),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Text(
          label,
          style: AppTypography.headline.copyWith(color: color),
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final white = palette.textOnAccent;
    return Scaffold(
      backgroundColor: palette.photoBackdrop,
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
              child: Row(
                children: [
                  Semantics(
                    button: true,
                    label: 'Закрыть',
                    child: Tooltip(
                      message: 'Закрыть',
                      child: InkResponse(
                        onTap: () => Navigator.of(context).pop(),
                        radius: 24,
                        child: const DesignIcon('photo-close-44', size: 44),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      children: [
                        Text(
                          readableDrugName(name),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.center,
                          style: AppTypography.headline.copyWith(color: white),
                        ),
                        const SizedBox(height: 2),
                        Opacity(
                          opacity: 0.6,
                          child: Text(
                            caption,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.center,
                            style: AppTypography.bodySmall.copyWith(
                              color: white,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  // Balances the close button, so the title is centred.
                  const SizedBox(width: 56),
                ],
              ),
            ),
            Expanded(
              child: Center(
                child: InteractiveViewer(
                  maxScale: 4,
                  child: Image(
                    image: image,
                    width: double.infinity,
                    fit: BoxFit.fitWidth,
                    semanticLabel:
                        semanticLabel ??
                        'Фото упаковки ${readableDrugName(name)}',
                    errorBuilder: (_, _, _) => const Center(
                      child: DesignIcon('form-bandage-24', size: 24),
                    ),
                  ),
                ),
              ),
            ),
            ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 56),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  if (onReplace case final replace?)
                    _action(context, 'Заменить', white, replace),
                  if (onDelete case final delete?)
                    _action(context, 'Удалить', palette.fail, delete),
                ],
              ),
            ),
            if (onReplace != null) const SizedBox(height: 24),
          ],
        ),
      ),
    );
  }
}
