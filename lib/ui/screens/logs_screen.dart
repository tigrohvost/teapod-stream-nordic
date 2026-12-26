import '../../core/services/temporary_export_store.dart';
import '../../core/services/diagnostic_redactor.dart';
import '../../providers/config_provider.dart';
import '../../providers/settings_provider.dart';
import '../../protocols/xray/xray_engine.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';
import '../../core/models/vpn_log_entry.dart';
import '../../core/services/log_service.dart';
import '../../providers/vpn_provider.dart';
import '../theme/app_colors.dart';
import '../theme/app_theme.dart';
import '../widgets/hero_panel.dart';
import '../widgets/breadcrumb_bar.dart';

class LogsScreen extends ConsumerStatefulWidget {
  /// Имя родительского экрана для breadcrumb; null — экран без breadcrumb.
  final String? breadcrumbParent;
  const LogsScreen({super.key, this.breadcrumbParent});

  @override
  ConsumerState<LogsScreen> createState() => _LogsScreenState();
}

class _LogsScreenState extends ConsumerState<LogsScreen> {
  final _scrollController = ScrollController();
  bool _autoScroll = true;
  bool _clearing = false;
  // empty = all
  final Set<LogLevel> _filters = {};

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
  }

  @override
  void dispose() {
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_scrollController.hasClients) return;
    final pos = _scrollController.position;
    final atBottom = pos.pixels >= pos.maxScrollExtent - 50;
    if (!atBottom && _autoScroll) setState(() => _autoScroll = false);
  }

  void _scrollToBottom() {
    if (!_scrollController.hasClients) return;
    _scrollController.jumpTo(_scrollController.position.maxScrollExtent);
  }

  Future<void> _confirmClear() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: const Text('Очистить журнал?'),
        content: const Text(
          'Будут удалены все записи, включая скрытые фильтрами.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Отмена'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Очистить'),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true) return;
    setState(() => _clearing = true);
    final logs = ref.read(logServiceProvider.notifier);
    try {
      await ref.read(vpnProvider.notifier).clearNativeLogs();
      logs.clear();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Не удалось полностью очистить журнал. Повторите попытку.',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _clearing = false);
    }
  }

  Future<void> _exportLogs() async {
    try {
      await _prepareAndShareLogs();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Не удалось экспортировать журнал. Повторите попытку.',
            ),
          ),
        );
      }
    }
  }

  Future<void> _prepareAndShareLogs() async {
    final srcPath = await ref.read(vpnProvider.notifier).getLogFilePath();
    if (!mounted) return;
    if (srcPath == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Нет файла журнала для экспорта')),
      );
      return;
    }
    final src = File(srcPath);
    if (!await src.exists() || await src.length() == 0) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Лог пуст'),
            duration: Duration(seconds: 2),
          ),
        );
      }
      return;
    }
    if (!mounted) return;
    final configs = await ref.read(configProvider.future);
    if (!mounted) return;
    final settings = await ref.read(settingsProvider.future);
    if (!mounted) return;
    final mode = ref.read(vpnProvider.notifier).lastAppliedMode;
    final failure = ref.read(vpnProvider).error ?? 'нет';
    final versions = await XrayEngine().getBinaryVersions();
    final package = await PackageInfo.fromPlatform();
    if (!mounted) return;
    final secrets = <String>[
      settings.socksUser,
      settings.socksPassword,
      ref.read(vpnProvider).activeSocksUser,
      ref.read(vpnProvider).activeSocksPassword,
      ...configs.subscriptions.map((s) => s.url),
      for (final c in configs.configs) ...[
        c.address,
        c.sni ?? '',
        c.uuid,
        c.password ?? '',
        c.rawUri ?? '',
        c.publicKey ?? '',
        c.obfsPassword ?? '',
        c.wsPath ?? '',
        c.wsHost ?? '',
        c.grpcServiceName ?? '',
        c.shortId ?? '',
        c.spiderX ?? '',
        c.postQuantumKey ?? '',
        ...DiagnosticRedactor.secretsFromXrayJson(c.rawXrayConfig),
      ],
    ];
    final report = DiagnosticRedactor.redact(
      'TeapodStream ${package.version} (${package.buildNumber})\n'
      'Core: ${versions['xray']}\nРежим: $mode\nЭтап/ошибка: $failure\n\n${await src.readAsString()}',
      secrets: secrets,
    );
    if (!mounted) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Диагностический отчёт'),
        content: SizedBox(
          width: double.maxFinite,
          child: SingleChildScrollView(
            child: Text(
              'Версия, режим, ошибки и журнал с удалёнными секретами. Проверьте содержимое перед передачей.\n\n$report',
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Отмена'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Поделиться'),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true) return;
    final tmp = await TemporaryExportStore.create(
      report,
      prefix: 'teapod_report_',
      extension: 'txt',
    );
    await Share.shareXFiles([
      XFile(tmp.path, mimeType: 'text/plain'),
    ], subject: 'TeapodStream Diagnostics');
  }

  Color _lvlColor(LogLevel lvl, TeapodTokens t) => switch (lvl) {
    LogLevel.error => t.dangerText,
    LogLevel.warning => t.warningText,
    LogLevel.info => t.accentText,
    LogLevel.debug => t.textMuted,
  };

  String _lvlTag(LogLevel lvl) => switch (lvl) {
    LogLevel.error => 'ERR',
    LogLevel.warning => 'WRN',
    LogLevel.info => 'INF',
    LogLevel.debug => 'DBG',
  };

  static String _fmtTs(DateTime ts) =>
      '${ts.hour.toString().padLeft(2, '0')}:'
      '${ts.minute.toString().padLeft(2, '0')}:'
      '${ts.second.toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final logs = ref.watch(logServiceProvider);
    final t = Theme.of(context).extension<TeapodTokens>()!;

    final filtered = _filters.isEmpty
        ? logs
        : logs.where((e) => _filters.contains(e.level)).toList();

    final lastTs = logs.isNotEmpty ? _fmtTs(logs.last.timestamp) : '--:--:--';
    final bufStr = logs.length.toString().padLeft(4, '0');

    final errCount = logs.where((e) => e.level == LogLevel.error).length;
    final wrnCount = logs.where((e) => e.level == LogLevel.warning).length;
    final infCount = logs.where((e) => e.level == LogLevel.info).length;
    final dbgCount = logs.where((e) => e.level == LogLevel.debug).length;

    final padding = MediaQuery.paddingOf(context);
    final size = MediaQuery.sizeOf(context);
    final width = size.width - padding.horizontal;
    final textSize = MediaQuery.textScalerOf(context).scale(12);
    final compact =
        size.height - padding.vertical < 500 || width < 360 || textSize > 15;
    final stackedEntry = width < 28 * textSize;
    final actionStyle = IconButton.styleFrom(
      minimumSize: const Size.square(48),
      foregroundColor: t.textDim,
    );
    final actions = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          style: actionStyle,
          tooltip: 'Диагностика туннеля',
          onPressed: () => ref.read(vpnProvider.notifier).dumpTunnelDiag(),
          icon: const Icon(Icons.monitor_heart_outlined),
        ),
        IconButton(
          style: actionStyle,
          tooltip: 'Экспорт журнала',
          onPressed: _exportLogs,
          icon: const Icon(Icons.upload_file_rounded),
        ),
        IconButton(
          style: actionStyle,
          tooltip: 'Очистить журнал',
          onPressed: _clearing ? null : _confirmClear,
          icon: const Icon(Icons.delete_sweep_rounded),
        ),
      ],
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_autoScroll && mounted) _scrollToBottom();
    });

    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            if (compact)
              Row(
                children: [
                  if (widget.breadcrumbParent != null ||
                      Navigator.canPop(context))
                    IconButton(
                      tooltip: 'Назад',
                      onPressed: () => Navigator.maybePop(context),
                      icon: const Icon(Icons.arrow_back),
                    ),
                  Expanded(
                    child: Tooltip(
                      message: 'Последняя запись · $lastTs',
                      child: Text(
                        'Журнал',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTheme.sans(
                          size: 14,
                          weight: FontWeight.w600,
                          color: t.text,
                        ),
                      ),
                    ),
                  ),
                  actions,
                ],
              )
            else ...[
              // ── Console header strip ────────────────────────────
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  border: Border(bottom: BorderSide(color: t.line)),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'teapod.stream // logs',
                      style: AppTheme.mono(
                        size: 10,
                        color: t.textMuted,
                        letterSpacing: 1,
                      ),
                    ),
                    Text(
                      'buf[$bufStr]',
                      style: AppTheme.mono(
                        size: 10,
                        color: t.textMuted,
                        letterSpacing: 1,
                      ),
                    ),
                  ],
                ),
              ),
              if (widget.breadcrumbParent != null)
                BreadcrumbBar(
                  t: t,
                  parent: widget.breadcrumbParent!,
                  current: 'logs',
                ),

              // ── Hero panel ──────────────────────────────────────
              HeroPanel(
                t: t,
                tagline: 'ЖУРНАЛ · XRAY · TUN2SOCKS',
                title: 'LOGS',
                subtitle: Row(
                  children: [
                    Flexible(
                      child: Text(
                        'last $lastTs · stream live',
                        style: AppTheme.mono(
                          size: 11,
                          color: t.textDim,
                          letterSpacing: 0.5,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    _PulseDot(color: t.accent),
                  ],
                ),
                trailing: actions,
              ),
            ],

            // ── Filter tabs ──────────────────────────────────────
            IntrinsicHeight(
              child: Container(
                decoration: BoxDecoration(
                  border: Border(bottom: BorderSide(color: t.line)),
                ),
                child: Row(
                  children: [
                    _FilterTab(
                      t: t,
                      label: 'ALL',
                      count: logs.length,
                      active: _filters.isEmpty,
                      color: t.text,
                      last: false,
                      onTap: () => setState(() => _filters.clear()),
                    ),
                    _FilterTab(
                      t: t,
                      label: 'ERR',
                      count: errCount,
                      active: _filters.contains(LogLevel.error),
                      color: t.dangerText,
                      last: false,
                      onTap: () => setState(
                        () => _filters.contains(LogLevel.error)
                            ? _filters.remove(LogLevel.error)
                            : _filters.add(LogLevel.error),
                      ),
                    ),
                    _FilterTab(
                      t: t,
                      label: 'WRN',
                      count: wrnCount,
                      active: _filters.contains(LogLevel.warning),
                      color: t.warningText,
                      last: false,
                      onTap: () => setState(
                        () => _filters.contains(LogLevel.warning)
                            ? _filters.remove(LogLevel.warning)
                            : _filters.add(LogLevel.warning),
                      ),
                    ),
                    _FilterTab(
                      t: t,
                      label: 'INF',
                      count: infCount,
                      active: _filters.contains(LogLevel.info),
                      color: t.accentText,
                      last: false,
                      onTap: () => setState(
                        () => _filters.contains(LogLevel.info)
                            ? _filters.remove(LogLevel.info)
                            : _filters.add(LogLevel.info),
                      ),
                    ),
                    _FilterTab(
                      t: t,
                      label: 'DBG',
                      count: dbgCount,
                      active: _filters.contains(LogLevel.debug),
                      color: t.textMuted,
                      last: true,
                      onTap: () => setState(
                        () => _filters.contains(LogLevel.debug)
                            ? _filters.remove(LogLevel.debug)
                            : _filters.add(LogLevel.debug),
                      ),
                    ),
                  ],
                ),
              ),
            ),

            // ── Log list ─────────────────────────────────────────
            Expanded(
              child: filtered.isEmpty
                  ? Center(
                      child: Text(
                        '[ stream empty ]',
                        style: AppTheme.mono(
                          size: 12,
                          color: t.textMuted,
                          letterSpacing: 1,
                        ),
                      ),
                    )
                  : ListView.builder(
                      controller: _scrollController,
                      itemCount: filtered.length,
                      itemBuilder: (ctx, i) {
                        final e = filtered[i];
                        final lvlColor = _lvlColor(e.level, t);
                        final metadata = Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              _fmtTs(e.timestamp),
                              style: AppTheme.mono(
                                size: 10,
                                color: t.textMuted,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              _lvlTag(e.level),
                              style: AppTheme.mono(
                                size: 10,
                                weight: FontWeight.w700,
                                color: lvlColor,
                                letterSpacing: 0.5,
                              ),
                            ),
                          ],
                        );
                        final message = Text(
                          e.message,
                          style: AppTheme.mono(size: 10, color: t.text),
                        );
                        return Container(
                          padding: const EdgeInsets.fromLTRB(10, 6, 20, 6),
                          decoration: BoxDecoration(
                            border: Border(
                              bottom: BorderSide(color: t.lineSoft),
                            ),
                          ),
                          child: stackedEntry
                              ? Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [metadata, message],
                                )
                              : Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    metadata,
                                    const SizedBox(width: 12),
                                    Expanded(child: message),
                                  ],
                                ),
                        );
                      },
                    ),
            ),

            // ── Footer ───────────────────────────────────────────
            Semantics(
              button: true,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () {
                  setState(() => _autoScroll = !_autoScroll);
                  if (_autoScroll) _scrollToBottom();
                },
                child: Container(
                  constraints: const BoxConstraints(minHeight: 48),
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  decoration: BoxDecoration(
                    border: Border(top: BorderSide(color: t.line)),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        _autoScroll ? Icons.pause : Icons.arrow_downward,
                        color: t.accentText,
                        size: 20,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          _autoScroll ? 'Автопрокрутка' : 'К последним',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTheme.sans(
                            size: 12,
                            color: _autoScroll ? t.accentText : t.textMuted,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        '${filtered.length}/${logs.length}',
                        style: AppTheme.mono(size: 10, color: t.textMuted),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ── Filter tab ────────────────────────────────────────────────────

class _FilterTab extends StatelessWidget {
  final TeapodTokens t;
  final String label;
  final int count;
  final bool active;
  final Color color;
  final bool last;
  final VoidCallback onTap;

  const _FilterTab({
    required this.t,
    required this.label,
    required this.count,
    required this.active,
    required this.color,
    required this.last,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(
            color: active ? color.withAlpha(0x14) : Colors.transparent,
            border: Border(
              right: last ? BorderSide.none : BorderSide(color: t.line),
              bottom: active
                  ? BorderSide(color: color, width: 2)
                  : const BorderSide(color: Colors.transparent, width: 2),
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                label,
                style: AppTheme.mono(
                  size: 10,
                  weight: active ? FontWeight.w700 : FontWeight.normal,
                  color: active ? color : t.textDim,
                  letterSpacing: 1,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                '$count',
                style: AppTheme.mono(
                  size: 9,
                  color: active ? color : t.textMuted,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ── Pulse dot ─────────────────────────────────────────────────────

class _PulseDot extends StatefulWidget {
  final Color color;
  const _PulseDot({required this.color});

  @override
  State<_PulseDot> createState() => _PulseDotState();
}

class _PulseDotState extends State<_PulseDot>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: Tween(begin: 0.3, end: 1.0).animate(_ctrl),
      child: Container(
        width: 6,
        height: 6,
        decoration: BoxDecoration(color: widget.color, shape: BoxShape.circle),
      ),
    );
  }
}
