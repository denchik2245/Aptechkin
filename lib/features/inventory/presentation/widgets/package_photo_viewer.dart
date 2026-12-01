import 'package:aptechka/core/design/design.dart';
import 'package:aptechka/core/utils/drug_text.dart';
import 'package:aptechka/core/widgets/design_icon.dart';
import 'package:aptechka/features/inventory/data/drug_photo_catalog.dart';
import 'package:flutter/material.dart';

/// Figma «Фото / Во весь экран» (879:14917): black backdrop, the close
/// button on the left and the name with the photo's caption in the middle,
/// the photo across the whole width. The bottom «Заменить» / «Удалить»
/// belong to the user's own photos, which the app cannot take yet: the
/// catalog photo is only shown, its caption names the source.
Future<void> showPackagePhoto(
  BuildContext context, {
  required DrugPhoto photo,
  required String name,
}) => Navigator.of(context, rootNavigator: true).push(
  PageRouteBuilder<void>(
    opaque: true,
    fullscreenDialog: true,
    pageBuilder: (_, _, _) => _PhotoViewer(photo: photo, name: name),
    transitionsBuilder: (_, animation, _, child) =>
        FadeTransition(opacity: animation, child: child),
  ),
);

class _PhotoViewer extends StatelessWidget {
  const _PhotoViewer({required this.photo, required this.name});
  final DrugPhoto photo;
  final String name;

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
                            photo.credit,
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
                  child: Image.asset(
                    photo.asset,
                    width: double.infinity,
                    fit: BoxFit.fitWidth,
                    semanticLabel: 'Фото упаковки ${readableDrugName(name)}',
                    errorBuilder: (_, _, _) => const Center(
                      child: DesignIcon('form-bandage-24', size: 24),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 56),
          ],
        ),
      ),
    );
  }
}
