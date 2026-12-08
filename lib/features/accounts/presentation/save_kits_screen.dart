import 'package:aptechka/core/platform/device_words.dart';
import 'package:aptechka/app/routes.dart';
import 'package:aptechka/core/design/design.dart';
import 'package:aptechka/core/ui/app_button.dart';
import 'package:aptechka/core/ui/app_toast.dart';
import 'package:aptechka/core/ui/settings_list.dart';
import 'package:aptechka/core/utils/russian_count.dart';
import 'package:aptechka/features/accounts/application/cloud_account_controller.dart';
import 'package:aptechka/features/accounts/application/cloud_sync_controller.dart';
import 'package:aptechka/features/accounts/domain/cloud_account.dart';
import 'package:aptechka/features/accounts/domain/cloud_sync.dart';
import 'package:aptechka/features/accounts/domain/cloud_sync_status.dart';
import 'package:aptechka/features/accounts/presentation/account_screen.dart';
import 'package:aptechka/features/inventory/application/medicine_controller.dart';
import 'package:aptechka/features/settings/presentation/settings_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

/// «Настройки / Сохранить аптечки в аккаунт» (1160:24930): the phone's own
/// kits with a check each (all checked at first), «Сохранить N аптечки»
/// and «Позже». Saving again changes nothing: a kit keeps its id.
class SaveKitsScreen extends ConsumerStatefulWidget {
  const SaveKitsScreen({super.key});

  @override
  ConsumerState<SaveKitsScreen> createState() => _SaveKitsScreenState();
}

class _SaveKitsScreenState extends ConsumerState<SaveKitsScreen> {
  /// Kits the person unchecked; new kits of the phone start checked.
  final _unchecked = <String>{};
  bool _busy = false;

  Future<void> _save(Set<String> ids) async {
    setState(() => _busy = true);
    await ref.read(cloudSyncProvider.notifier).saveKits(ids);
    if (!mounted) return;
    final sync = ref.read(cloudSyncProvider);
    _close();
    showAppToast(
      context,
      sync.phase == CloudSyncPhase.saved
          ? 'Аптечки сохранены в облаке'
          : 'Сохраним, когда появится интернет',
    );
  }

  void _close() =>
      context.canPop() ? context.pop() : context.go(AppRoutes.settings);

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final account = ref.watch(accountProvider).asData?.value.account;
    final app = ref.watch(appControllerProvider).asData?.value;
    if (account == null || app == null) {
      return const SettingsPage(title: 'Аккаунт', children: []);
    }
    final kits = kitsOnlyOnPhone(app, account.id);
    final chosen = {
      for (final kit in kits)
        if (!_unchecked.contains(kit.id)) kit.id,
    };
    return SettingsPage(
      title: 'Аккаунт',
      children: [
        AccountTextCard(
          title: 'Сохранить аптечки с этого телефона?',
          text:
              'Вы вошли как ${_who(account)}. Отметьте, что сохранить в '
              'облаке.',
        ),
        SettingsSection(
          title: 'Аптечки ${onThisDevice()}',
          footnote: kits.isEmpty
              ? 'Все аптечки ${ofThisDevice()} уже в облаке.'
              : 'Вместе с упаковками сохраним места хранения, курсы и '
                    'историю приёма. Если запустить ещё раз, дубликатов не '
                    'будет.',
          child: kits.isEmpty
              ? const SizedBox.shrink()
              : SettingsGroup(
                  children: [
                    for (final kit in kits)
                      SettingsRow(
                        title: kit.name,
                        subtitle: _count(app.medicinesIn(kit.id).length),
                        trailing: chosen.contains(kit.id)
                            ? SettingsTrailing.check
                            : SettingsTrailing.none,
                        onTap: () => setState(() {
                          if (!_unchecked.remove(kit.id)) {
                            _unchecked.add(kit.id);
                          }
                        }),
                      ),
                  ],
                ),
        ),
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (kits.isEmpty)
              AppButton(label: 'Готово', onPressed: _close)
            else
              AppButton(
                label: chosen.isEmpty
                    ? 'Сохранить'
                    : 'Сохранить ${russianCount(chosen.length, 'аптечку', 'аптечки', 'аптечек')}',
                onPressed: _busy || chosen.isEmpty ? null : () => _save(chosen),
              ),
            const SizedBox(height: 4),
            if (kits.isNotEmpty)
              Center(
                child: AppTextButton(
                  label: 'Позже',
                  color: palette.textSecondary,
                  onPressed: _busy ? null : _close,
                ),
              ),
          ],
        ),
      ],
    );
  }

  static String _who(CloudAccount account) =>
      account.name == CloudAccount.defaultName
          ? account.email ?? account.name
          : account.name;

  static String _count(int count) => count == 0
      ? 'Пусто'
      : russianCount(count, 'лекарство', 'лекарства', 'лекарств');
}
