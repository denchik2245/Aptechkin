import 'package:aptechka/core/design/design.dart';
import 'package:aptechka/core/ui/info_card.dart';
import 'package:aptechka/features/accounts/application/cloud_account_controller.dart';
import 'package:aptechka/features/accounts/data/account_api.dart';
import 'package:aptechka/features/accounts/domain/account_errors.dart';
import 'package:aptechka/features/medicines/domain/medicine.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

// Private results never enter the shared Medicine document.
typedef LeafletKey = (String?, String?, String, String, String);
final privateLeafletsProvider = Provider((ref) {
  ref.watch(
    accountProvider.select((state) {
      final account = state.asData?.value.account;
      return account?.leafletSearch == true ? account?.id : null;
    }),
  );
  return <LeafletKey, LeafletResult>{};
});

class LeafletResult {
  const LeafletResult(
    this.description,
    this.text,
    this.source,
    this.label,
    this.external,
    this.original,
    this.points,
    this.registrationNote,
    this.fromLeaflet,
  );
  final String? description;
  final String text;
  final Uri source;
  final String label;
  final bool external;
  final Uri? original;
  final List<(String, String)> points;
  final String? registrationNote;
  final bool fromLeaflet;
}

class LeafletCard extends StatefulWidget {
  const LeafletCard({
    required this.api,
    required this.medicine,
    this.initial,
    this.onResult,
    super.key,
  });

  final AccountApi api;
  final Medicine medicine;
  final LeafletResult? initial;
  final ValueChanged<LeafletResult>? onResult;

  @override
  State<LeafletCard> createState() => _LeafletCardState();
}

class _LeafletCardState extends State<LeafletCard> {
  bool loading = false;
  bool expanded = false;
  String? error;
  late LeafletResult? result = widget.initial;

  Future<void> load() async {
    if (loading) return;
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final item = widget.medicine;
      final data = await widget.api.leaflet({
        'gtin': item.gtin,
        'registrationId': item.registrationId,
        'name': item.name,
        'form': item.form,
        'dosage': item.dosage,
      });
      if (!mounted) return;
      final link = Uri.parse(data['source'] as String);
      if (link.scheme != 'https' || link.host.isEmpty) {
        throw const FormatException();
      }
      final page = data['page'] as int?;
      final description = data['description'] as String?;
      final steps = (data['steps'] as List?)?.cast<String>() ?? const [];
      final registry = data['kind'] == 'registry';
      final external = data['kind'] == 'external';
      final original = Uri.tryParse(data['officialSource'] as String? ?? '');
      final instruction = (data['instruction'] as String?)?.trim() ?? '';
      if (external && (link.host != 'apteka.ru' || instruction.isEmpty)) {
        throw const FormatException();
      }
      final source = page == null ? link : link.replace(fragment: 'page=$page');
      final label = external
          ? 'Источник · Apteka.ru'
          : registry
          ? 'Источник · карточка ГРЛС'
          : data['kind'] == 'manufacturer'
          ? 'Источник · инструкция производителя'
          : 'Источник · инструкция ГРЛС';
      final text = instruction.isNotEmpty
          ? instruction
          : [
              if (steps.isNotEmpty) "• ${steps.join('.\n• ')}.",
              if (registry)
                'Откройте карточку в реестре и нажмите «Показать инструкции». Сверьте форму и дозировку.'
              else if (steps.isEmpty)
                'Способ применения и дозы не удалось извлечь. Подтвердить текст в справочнике тоже не удалось. Откройте оригинал по ссылке ниже.'
              else if (page != null)
                'Дозы и интервалы указаны на стр. $page оригинала.',
            ].join('\n\n');
      final points = [
        for (final entry in (data['points'] as List? ?? const []))
          if (entry is Map &&
              entry['title'] is String &&
              entry['text'] is String)
            (entry['title'] as String, entry['text'] as String),
      ];
      final value = LeafletResult(
        description,
        text,
        source,
        label,
        external,
        original?.scheme == 'https' && original!.host.isNotEmpty
            ? original
            : null,
        points,
        data['registrationNote'] as String?,
        data['descriptionKind'] == 'leaflet',
      );
      result = value;
      widget.onResult?.call(value);
    } catch (e) {
      error = switch (e is AccountApiException ? e.code : '') {
        'leaflet_missing' => 'Не удалось точно определить упаковку. Выберите препарат из каталога или отсканируйте штрихкод.',
        'leaflet_unverified' => 'Не удалось подтвердить совпадение в реестре и справочнике. Сверьтесь с вкладышем из упаковки.',
        'leaflet_source' =>
          'Не удалось проверить оригинал. Сверьтесь с вкладышем в упаковке.',
        'leaflet_busy' =>
          'Поиск уже выполняется. Повторите через несколько секунд.',
        _ => 'Не удалось получить краткую инструкцию. Попробуйте позже.',
      };
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> openSource(Uri uri) async {
    try {
      if (await launchUrl(uri)) return;
    } catch (_) {
      // A PDF viewer may not be installed.
    }
    if (mounted) setState(() => error = 'Не удалось открыть оригинал.');
  }

  @override
  Widget build(BuildContext context) {
    final value = result;
    if (value == null) {
      return InfoCard(
        title: 'Инструкция',
        text: loading
            ? 'Сначала проверяем официальные источники, затем сверяем данные со справочником…'
            : error ?? 'Ищем в ГРЛС и у производителя. Если текста нет, проверяем Apteka.ru.',
        caption: 'Поиск по данным препарата. В GigaChat передаются только официальные показания.',
        linkLabel: loading ? null : 'Получить краткую инструкцию',
        onLink: loading ? null : load,
      );
    }
    final colors = context.palette;
    final accent = value.external ? colors.warning : colors.brandPrimary;
    final points = value.points;
    final caption = AppTypography.caption.copyWith(
      color: colors.textSecondary,
      height: 1.4,
    );
    final body = AppTypography.bodySmall.copyWith(
      color: colors.textPrimary,
      height: 1.42,
    );
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 10),
      decoration: BoxDecoration(
        color: colors.surfaceCard,
        borderRadius: BorderRadius.circular(AppRadius.md),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: Text(
              'Как применять',
              style: AppTypography.bodyLarge.copyWith(
                color: colors.textPrimary,
              ),
            ),
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              Icon(
                value.external
                    ? Icons.language_rounded
                    : Icons.verified_outlined,
                size: 16,
                color: accent,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  value.external
                      ? 'Сторонний источник · Apteka.ru'
                      : 'Официальный источник',
                  style: AppTypography.labelMedium.copyWith(
                    color: colors.textSecondary,
                  ),
                ),
              ),
            ],
          ),
          if (value.registrationNote case final note?) ...[
            const SizedBox(height: 8),
            Text(note, style: caption),
          ],
          if (points.isEmpty) ...[
            const SizedBox(height: 16),
            Text(value.text, style: body),
          ],
          for (var i = 0; i < points.length; i++) ...[
            const SizedBox(height: 16),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  constraints: const BoxConstraints(
                    minWidth: 26,
                    minHeight: 26,
                  ),
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: colors.brandPrimary.withValues(alpha: .11),
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    '${i + 1}',
                    style: AppTypography.labelLarge.copyWith(
                      color: colors.brandPrimary,
                    ),
                  ),
                ),
                const SizedBox(width: 11),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        points[i].$1,
                        style: AppTypography.bodyMedium.copyWith(
                          color: colors.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(points[i].$2, style: body),
                    ],
                  ),
                ),
              ],
            ),
          ],
          if (points.isNotEmpty && value.text.isNotEmpty) ...[
            TextButton(
              onPressed: () => setState(() => expanded = !expanded),
              child: Text(
                expanded ? 'Скрыть исходный текст' : 'Показать исходный текст',
              ),
            ),
            if (expanded) Text(value.text, style: body),
          ],
          Divider(height: 26, color: colors.divider),
          Text(
            'Справочная информация. Перед приёмом сверьтесь с инструкцией в упаковке и проконсультируйтесь с врачом.',
            style: caption,
          ),
          if (error != null) Text(error!, style: caption),
          for (final link in [
            (value.label, value.source),
            if (value.original case final original?)
              ('Открыть официальный источник', original),
          ])
            TextButton(
              style: TextButton.styleFrom(
                alignment: Alignment.centerLeft,
                padding: EdgeInsets.zero,
                foregroundColor: colors.brandPrimary,
              ),
              onPressed: () => openSource(link.$2),
              child: Row(
                children: [
                  Flexible(
                    child: Text(link.$1, style: AppTypography.labelLarge),
                  ),
                  const SizedBox(width: 6),
                  const Icon(Icons.open_in_new_rounded, size: 16),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
