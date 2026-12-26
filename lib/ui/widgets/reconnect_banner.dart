import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../providers/config_provider.dart';
import '../../providers/vpn_provider.dart';
import '../theme/app_colors.dart';
import '../theme/app_theme.dart';

/// Applying settings can also change the server after AUTO or an import.
/// Show both endpoints before the switch, even from the settings screens.
Future<void> applyConnectionChanges(BuildContext context, WidgetRef ref) async {
  final selected = ref.read(effectiveConfigProvider);
  if (selected == null) return;
  final vpn = ref.read(vpnProvider);
  if (!vpn.isConnected) return;
  final target = selected.connectionIdentity;
  if (vpn.appliedServerIdentity != target) {
    final current = ref.read(appliedServerProvider);
    final from = current == null
        ? (vpn.appliedServerIdentity == null
              ? 'сервер неизвестен'
              : 'сервер вне списка')
        : current.name;
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: const Text('Сменить сервер?'),
        content: Text(
          'Сейчас · $from\nВыбран · ${selected.name}\n\n'
          'При переключении соединение ненадолго прервётся. '
          'Изменения настроек тоже вступят в силу.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Отмена'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Переключить'),
          ),
        ],
      ),
    );
    if (!context.mounted || confirm != true) return;
    if (ref.read(effectiveConfigProvider)?.connectionIdentity != target ||
        ref.read(vpnProvider).appliedServerIdentity !=
            vpn.appliedServerIdentity) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Сервер изменился. Проверьте выбор и повторите действие.',
          ),
        ),
      );
      return;
    }
  }
  await ref.read(vpnProvider.notifier).reconnectWithNewConfig();
}

class ReconnectBanner extends ConsumerWidget {
  const ReconnectBanner({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(pendingReconnectProvider)) return const SizedBox.shrink();
    final selected = ref.watch(effectiveConfigProvider);
    final t = Theme.of(context).extension<TeapodTokens>()!;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      decoration: BoxDecoration(
        color: t.accentFade,
        border: Border(bottom: BorderSide(color: t.accent)),
      ),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(
            selected == null
                ? 'Для применения настроек выберите сервер'
                : 'Настройки изменены',
            style: AppTheme.sans(size: 13, color: t.text),
          ),
          if (selected != null)
            TextButton(
              onPressed: () => applyConnectionChanges(context, ref),
              child: Text(
                'Переподключить',
                style: AppTheme.sans(size: 13, color: t.accentText),
              ),
            ),
        ],
      ),
    );
  }
}
