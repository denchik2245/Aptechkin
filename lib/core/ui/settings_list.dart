import 'package:aptechka/core/design/design.dart';
import 'package:aptechka/core/ui/chevron_arrow.dart';
import 'package:aptechka/core/widgets/design_icon.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

/// Figma «settings / icon / …» (1154:23704): a white 20 pt icon from
/// `assets/icons/figma/settings/` on a coloured tile. The «settings row»
/// tile is 30×30 with radius 8; the «Как сохранить» cards use 36×36 / 10.
class SettingsIconTile extends StatelessWidget {
  const SettingsIconTile(
    this.icon, {
    required this.color,
    this.size = 30,
    this.radius = 8,
    this.iconSize = 20,
    super.key,
  });

  /// File name in `assets/icons/figma/settings/` without `.svg`.
  final String icon;
  final Color color;
  final double size;
  final double radius;
  final double iconSize;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    alignment: Alignment.center,
    decoration: BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(radius),
    ),
    child: DesignIcon(
      'settings/$icon',
      size: iconSize,
      color: context.palette.textOnAccent,
    ),
  );
}

/// Right side of a [SettingsRow]: value + chevron, switch, check or nothing.
enum SettingsTrailing { chevron, toggle, check, none }

/// Figma «settings row» (1154:23861): optional icon tile, Body/Medium title
/// with a Body/Small detail, and a trailing value + chevron, switch or check.
/// Min height 56, padding 16 × 12, gaps 12.
class SettingsRow extends StatelessWidget {
  const SettingsRow({
    required this.title,
    this.titleColor,
    this.subtitle,
    this.subtitleColor,
    this.value,
    this.valueColor,
    this.icon,
    this.iconColor,
    this.trailing = SettingsTrailing.chevron,
    this.toggled = false,
    this.onChanged,
    this.onTap,
    super.key,
  });

  final String title;

  /// `text/primary` by default; `system/fail` for «Удалить аккаунт».
  final Color? titleColor;
  final String? subtitle;

  /// `text/secondary` by default; `system/warning` for «Запрещены на
  /// телефоне».
  final Color? subtitleColor;

  /// Body/Paragraph text before the chevron («Вкл.», «Вс, 10:00»).
  final String? value;

  /// `text/secondary` by default; brand blue for actions like «Проверить».
  final Color? valueColor;

  /// Icon name in `assets/icons/figma/settings/`; no tile when `null`.
  final String? icon;
  final Color? iconColor;
  final SettingsTrailing trailing;

  /// Switch position for [SettingsTrailing.toggle].
  final bool toggled;
  final ValueChanged<bool>? onChanged;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final isToggle = trailing == SettingsTrailing.toggle;
    final tap = isToggle && onChanged != null
        ? () => onChanged!(!toggled)
        : onTap;
    final row = InkWell(
      onTap: tap,
      child: LayoutBuilder(
        builder: (context, constraints) =>
            _content(context, maxValueWidth: constraints.maxWidth / 2),
      ),
    );
    return Semantics(
      button: !isToggle && tap != null,
      toggled: isToggle ? toggled : null,
      selected: trailing == SettingsTrailing.check ? true : null,
      enabled: tap != null,
      child: MergeSemantics(child: row),
    );
  }

  Widget _content(BuildContext context, {required double maxValueWidth}) {
    final palette = context.palette;
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 56),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          children: [
            if (icon != null) ...[
              SettingsIconTile(icon!, color: iconColor ?? palette.brandPrimary),
              const SizedBox(width: 12),
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: AppTypography.bodyMedium.copyWith(
                      color: titleColor ?? palette.textPrimary,
                    ),
                  ),
                  if (subtitle != null) ...[
                    const SizedBox(height: 2),
                    Text(
                      subtitle!,
                      style: AppTypography.bodySmall.copyWith(
                        color: subtitleColor ?? palette.textSecondary,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            if (trailing == SettingsTrailing.chevron && value != null) ...[
              const SizedBox(width: 12),
              // At most half the row, so large text wraps instead of
              // overflowing on a 320 pt screen.
              ConstrainedBox(
                constraints: BoxConstraints(maxWidth: maxValueWidth),
                child: Text(
                  value!,
                  textAlign: TextAlign.end,
                  style: AppTypography.paragraph.copyWith(
                    color: valueColor ?? palette.textSecondary,
                  ),
                ),
              ),
            ],
            switch (trailing) {
              SettingsTrailing.chevron => const Padding(
                padding: EdgeInsets.only(left: 12),
                child: ChevronArrow(),
              ),
              SettingsTrailing.toggle => Padding(
                padding: const EdgeInsets.only(left: 12),
                child: ExcludeSemantics(
                  child: CupertinoSwitch(
                    value: toggled,
                    onChanged: onChanged,
                    activeTrackColor: palette.brandPrimary,
                    inactiveTrackColor: palette.buttonSecondary,
                  ),
                ),
              ),
              SettingsTrailing.check => Padding(
                padding: const EdgeInsets.only(left: 12),
                child: DesignIcon(
                  'check-mark-20',
                  size: 20,
                  color: palette.textPrimary,
                ),
              ),
              SettingsTrailing.none => const SizedBox.shrink(),
            },
          ],
        ),
      ),
    );
  }
}

/// Figma «group» of settings rows: white card with radius 16 and
/// «settings divider» lines between rows — after the icon tile (58 pt,
/// [SettingsGroup.icons]) or from the text edge (16 pt).
class SettingsGroup extends StatelessWidget {
  const SettingsGroup({required this.children, super.key}) : inset = 16;

  /// Rows with icon tiles: «settings divider / inset=icon».
  const SettingsGroup.icons({required this.children, super.key}) : inset = 58;

  final List<Widget> children;
  final double inset;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Material(
      color: palette.surfaceCard,
      borderRadius: BorderRadius.circular(AppRadius.md),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0)
              Padding(
                padding: EdgeInsets.only(left: inset),
                child: Container(height: 1, color: palette.divider),
              ),
            children[i],
          ],
        ],
      ),
    );
  }
}

/// A block of a settings screen: Body/Medium `text/secondary` header,
/// content and a Body/Small footnote, both inset by 16, with 8 pt gaps.
class SettingsSection extends StatelessWidget {
  const SettingsSection({
    required this.child,
    this.title,
    this.footnote,
    super.key,
  });

  final String? title;
  final Widget child;
  final String? footnote;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (title != null) ...[
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Semantics(
              header: true,
              child: Text(
                title!,
                style: AppTypography.bodyMedium.copyWith(
                  color: palette.textSecondary,
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
        ],
        child,
        if (footnote != null) ...[
          const SizedBox(height: 8),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Text(
              footnote!,
              style: AppTypography.bodySmall.copyWith(
                color: palette.textSecondary,
              ),
            ),
          ),
        ],
      ],
    );
  }
}

/// White card with radius 16 and 16 pt padding («card» on settings screens).
class SettingsCard extends StatelessWidget {
  const SettingsCard({
    required this.child,
    this.padding = const EdgeInsets.all(16),
    super.key,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) => Container(
    padding: padding,
    decoration: BoxDecoration(
      color: context.palette.surfaceCard,
      borderRadius: BorderRadius.circular(AppRadius.md),
    ),
    child: child,
  );
}

/// The round 48 pt avatar of the account cards: `brand/primary` at 12 %
/// with the first letter of the name (H3, «А» for «Анна»), or
/// `settings / icon / user` when there is no account yet.
class AccountAvatar extends StatelessWidget {
  const AccountAvatar({this.initial, super.key});

  /// `null` — not signed in: the user icon.
  final String? initial;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Container(
      width: 48,
      height: 48,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: palette.brandPrimary.withValues(alpha: 0.12),
        shape: BoxShape.circle,
      ),
      child: initial == null
          ? DesignIcon('settings/user', size: 24, color: palette.brandPrimary)
          : ExcludeSemantics(
              child: Text(
                initial!,
                textScaler: TextScaler.noScaling,
                style: AppTypography.h3.copyWith(color: palette.brandPrimary),
              ),
            ),
    );
  }
}

/// The top of the account cards: [AccountAvatar], Body/Large title and
/// Body/Small text, 16 × 14 padding, 12 pt gaps; a chevron when [onTap]
/// is set. «profile» of «Настройки / Аккаунт» (1160:25103) is this row on
/// a white card.
class AccountHeader extends StatelessWidget {
  const AccountHeader({
    required this.title,
    required this.text,
    this.initial,
    this.onTap,
    super.key,
  });

  final String title;
  final String text;
  final String? initial;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final content = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      child: Row(
        children: [
          AccountAvatar(initial: initial),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: AppTypography.bodyLarge.copyWith(
                    color: palette.textPrimary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  text,
                  style: AppTypography.bodySmall.copyWith(
                    color: palette.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          if (onTap != null) ...[
            const SizedBox(width: 12),
            const ChevronArrow(),
          ],
        ],
      ),
    );
    if (onTap == null) return MergeSemantics(child: content);
    return Semantics(
      button: true,
      child: InkWell(onTap: onTap, child: content),
    );
  }
}

/// Figma «account — без входа» (1896:29959) and «profile» of «Настройки /
/// Главная — с аккаунтом» (1155:23999): [AccountHeader] with a chevron,
/// and under a divider the save status with a coloured dot («Сохранено
/// только на этом телефоне», «Всё сохранено в облаке · сегодня в 10:30»).
class SettingsAccountCard extends StatelessWidget {
  const SettingsAccountCard({
    required this.title,
    required this.text,
    required this.status,
    required this.statusColor,
    required this.onTap,
    this.initial,
    super.key,
  });

  final String title;
  final String text;
  final String status;
  final Color statusColor;
  final VoidCallback onTap;

  /// First letter of the account name; `null` — the «Войти» card.
  final String? initial;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Material(
      color: palette.surfaceCard,
      borderRadius: BorderRadius.circular(AppRadius.md),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AccountHeader(
            title: title,
            text: text,
            initial: initial,
            onTap: onTap,
          ),
          Padding(
            padding: const EdgeInsets.only(left: 16),
            child: Container(height: 1, color: palette.divider),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Row(
              children: [
                Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    color: statusColor,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    status,
                    style: AppTypography.bodySmall.copyWith(
                      color: palette.textSecondary,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
