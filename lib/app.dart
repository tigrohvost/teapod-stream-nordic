import 'core/services/temporary_export_store.dart';
import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'ui/theme/app_theme.dart';
import 'ui/theme/app_text_scaler.dart';
import 'ui/theme/app_colors.dart';
import 'ui/screens/home_screen.dart';
import 'ui/screens/configs_screen.dart';
import 'ui/screens/routing_screen.dart';
import 'ui/screens/settings_screen.dart';
import 'providers/config_provider.dart';
import 'providers/vpn_provider.dart';
import 'core/services/settings_service.dart';
import 'providers/settings_provider.dart';
import 'providers/update_provider.dart';
import 'providers/geo_provider.dart';
import 'providers/theme_provider.dart';
import 'core/services/deeplink_handler.dart';

/// Индекс активной вкладки. Отдельный provider, чтобы экраны
/// (например, Home при пустом списке конфигов) могли переключать вкладку.
class TabIndexNotifier extends Notifier<int> {
  @override
  int build() => 0;
  void set(int index) => state = index;
}

final tabIndexProvider = NotifierProvider<TabIndexNotifier, int>(
  TabIndexNotifier.new,
);

class TeapodApp extends StatelessWidget {
  const TeapodApp({super.key});

  @override
  Widget build(BuildContext context) {
    return const ProviderScope(child: _TeapodMaterialApp());
  }
}

class _TeapodMaterialApp extends ConsumerWidget {
  const _TeapodMaterialApp();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final themeMode = ref.watch(themeModeProvider);
    final accent = ref.watch(accentProvider);
    final palette = ref.watch(appPaletteProvider).value ?? AppPalette.nord;
    final fontScale = ref
        .watch(settingsProvider)
        .maybeWhen(
          data: (s) => s.fontScale == FontScale.large ? 1.2 : 1.0,
          orElse: () => 1.0,
        );
    return MaterialApp(
      title: 'TeapodStream',
      theme: AppTheme.build(Brightness.light, accent, palette: palette),
      darkTheme: AppTheme.build(Brightness.dark, accent, palette: palette),
      themeMode: themeMode,
      builder: (ctx, child) => MediaQuery(
        data: MediaQuery.of(ctx).copyWith(
          textScaler: AppTextScaler(
            MediaQuery.textScalerOf(ctx),
            minimum: fontScale,
          ),
        ),
        child: child!,
      ),
      home: const _AppShell(),
      debugShowCheckedModeBanner: false,
    );
  }
}

// ── App shell ─────────────────────────────────────────────────────

class _AppShell extends ConsumerStatefulWidget {
  const _AppShell();

  @override
  ConsumerState<_AppShell> createState() => _AppShellState();
}

class _AppShellState extends ConsumerState<_AppShell>
    with WidgetsBindingObserver {
  bool _autoConnectAttempted = false;
  StreamSubscription? _deeplinkSubscription;
  Timer? _updateCheckTimer;
  Future<void> _importQueue = Future.value();
  final _importEvents = <String>{};
  static const _importChannel = MethodChannel('com.teapodstream/vpn');

  static const _pages = [
    HomeScreen(),
    ConfigsScreen(),
    RoutingScreen(),
    SettingsScreen(),
  ];

  @override
  void initState() {
    super.initState();
    // No share can be in flight in a fresh process: drop every leftover
    // export, including share_plus's copies of backups with secrets.
    TemporaryExportStore.cleanup(olderThan: Duration.zero).ignore();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _replayImports();
      ref.read(vpnProvider.notifier).pingStaleConfigs();
      ref.read(geoProvider.notifier).check();
      if (_autoConnectAttempted) return;
      _autoConnectAttempted = true;
      _tryAutoConnect().catchError((Object _) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Не удалось подключиться автоматически. Проверьте настройки.',
            ),
          ),
        );
      });
      _scheduleUpdateCheck();
    });

    _deeplinkSubscription = vpnEvents.listen(_handleEvent);
  }

  @override
  void dispose() {
    _updateCheckTimer?.cancel();
    _deeplinkSubscription?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      ref.read(vpnProvider.notifier).onAppResumed();
    } else if (state == AppLifecycleState.paused) {
      ref.read(vpnProvider.notifier).onAppPaused();
    }
  }

  void _scheduleUpdateCheck() {
    _updateCheckTimer?.cancel();
    _updateCheckTimer = Timer(const Duration(seconds: 5), () {
      if (!mounted) {
        return;
      }
      final updateState = ref.read(updateProvider);
      if (updateState is UpdateIdle) {
        ref.read(updateProvider.notifier).checkForUpdate();
      }
    });
  }

  Future<void> _tryAutoConnect() async {
    final settings = await ref.read(settingsProvider.future);
    if (!mounted || !settings.autoConnect) return;
    await ref.read(configProvider.future);
    if (!mounted || ref.read(effectiveConfigProvider) == null) return;
    final current = ref.read(vpnProvider);
    if (current.isConnected || current.isBusy || current.isBlocked) return;
    // Ask the service first: on a cold UI start over a running session the
    // EventChannel replay may not have arrived yet.
    final native = await ref.read(vpnProvider.notifier).syncNativeState();
    if (!mounted ||
        native == null ||
        ref.read(settingsProvider).asData?.value.autoConnect != true ||
        ref.read(effectiveConfigProvider) == null) {
      return;
    }
    final vpnState = ref.read(vpnProvider);
    if (!vpnState.isConnected && !vpnState.isBusy && !vpnState.isBlocked) {
      await ref.read(vpnProvider.notifier).connect();
    }
  }

  void _handleEvent(dynamic event) {
    if (event is! Map) return;
    final type = event['type'];
    if (type != 'deeplink') return;
    final uri = event['uri'] as String?;
    if (uri == null || !mounted) return;
    final id = event['eventId'] as String?;
    if (id == null || !_importEvents.add(id)) return;
    _importQueue = _importQueue
        .then((_) async {
          if (!mounted) {
            return;
          }
          try {
            await DeeplinkHandler(context, ref).handleUri(uri);
          } catch (_) {
            if (mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text(
                    'Не удалось импортировать данные. Проверьте источник и формат.',
                  ),
                ),
              );
            }
          } finally {
            await _importChannel.invokeMethod<void>('ackDeeplink', {
              'eventId': id,
            });
            if (_importEvents.length > 128) {
              _importEvents.remove(_importEvents.first);
            }
          }
        })
        .catchError((Object _) {});
  }

  Future<void> _replayImports() async {
    try {
      final events = await _importChannel.invokeListMethod<dynamic>(
        'getPendingDeeplinks',
      );
      for (final event in events ?? []) {
        _handleEvent(event);
      }
    } catch (_) {
      /* Non-Android platforms do not deliver OS intents here. */
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<AsyncValue<ConfigState>>(configProvider, (prev, next) {
      final prevIds = prev?.maybeWhen(
        data: (d) => d.configs.map((c) => c.id).toSet(),
        orElse: () => null,
      );
      final nextIds = next.maybeWhen(
        data: (d) => d.configs.map((c) => c.id).toSet(),
        orElse: () => null,
      );
      if (nextIds == null) return;
      if (nextIds.difference(prevIds ?? const <String>{}).isNotEmpty) {
        ref.read(vpnProvider.notifier).pingStaleConfigs();
      }
    });

    final updateState = ref.watch(updateProvider);
    final hasUpdate =
        updateState is UpdateAvailable ||
        updateState is UpdateDownloading ||
        updateState is UpdateDownloaded;

    // Sync nav bar color with active theme
    final t = Theme.of(context).extension<TeapodTokens>()!;
    SystemChrome.setSystemUIOverlayStyle(
      SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Theme.of(context).brightness == Brightness.dark
            ? Brightness.light
            : Brightness.dark,
        systemNavigationBarColor: t.bg,
        systemNavigationBarIconBrightness:
            Theme.of(context).brightness == Brightness.dark
            ? Brightness.light
            : Brightness.dark,
      ),
    );

    ref.listen<int>(
      tabIndexProvider,
      (_, index) => ref.read(vpnProvider.notifier).setStatsVisible(index == 0),
    );
    final currentIndex = ref.watch(tabIndexProvider);
    return Scaffold(
      body: IndexedStack(index: currentIndex, children: _pages),
      bottomNavigationBar: _ConsoleTabBar(
        currentIndex: currentIndex,
        hasUpdateBadge: hasUpdate,
        onTap: (i) => ref.read(tabIndexProvider.notifier).set(i),
      ),
    );
  }
}

// ── Custom console tab bar ────────────────────────────────────────

class _ConsoleTabBar extends ConsumerWidget {
  final int currentIndex;
  final bool hasUpdateBadge;
  final void Function(int) onTap;

  const _ConsoleTabBar({
    required this.currentIndex,
    required this.hasUpdateBadge,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = Theme.of(context).extension<TeapodTokens>()!;

    final items = [
      _TabItem(icon: _TabIcon.shield, label: 'VPN'),
      _TabItem(icon: _TabIcon.key, label: 'Конфиги'),
      _TabItem(icon: _TabIcon.route, label: 'Маршрут'),
      _TabItem(icon: _TabIcon.cog, label: 'Настройки', badge: hasUpdateBadge),
    ];

    return Container(
      decoration: BoxDecoration(
        color: t.bg,
        border: Border(top: BorderSide(color: t.line, width: 1)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 10, 8, 6),
          child: Row(
            children: items.asMap().entries.map((e) {
              final idx = e.key;
              final item = e.value;
              final active = idx == currentIndex;
              return Expanded(
                child: Semantics(
                  label: item.label,
                  button: true,
                  selected: active,
                  child: GestureDetector(
                    onTap: () => onTap(idx),
                    behavior: HitTestBehavior.opaque,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        // Active underline indicator
                        Container(
                          width: 28,
                          height: 2,
                          color: active ? t.accent : Colors.transparent,
                        ),
                        const SizedBox(height: 5),
                        Stack(
                          clipBehavior: Clip.none,
                          children: [
                            _SvgTabIcon(
                              icon: item.icon,
                              color: active ? t.accent : t.textMuted,
                            ),
                            if (item.badge)
                              Positioned(
                                right: -3,
                                top: -3,
                                child: Container(
                                  width: 7,
                                  height: 7,
                                  decoration: BoxDecoration(
                                    color: t.danger,
                                    shape: BoxShape.circle,
                                  ),
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          item.label.toUpperCase(),
                          textAlign: TextAlign.center,
                          style: AppTheme.mono(
                            size: 10,
                            color: active ? t.accentText : t.textMuted,
                            letterSpacing: 0.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            }).toList(),
          ),
        ),
      ),
    );
  }
}

class _TabItem {
  final _TabIcon icon;
  final String label;
  final bool badge;
  const _TabItem({required this.icon, required this.label, this.badge = false});
}

enum _TabIcon { shield, key, route, cog }

class _SvgTabIcon extends StatelessWidget {
  final _TabIcon icon;
  final Color color;
  const _SvgTabIcon({required this.icon, required this.color});

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: const Size(20, 20),
      painter: _TabIconPainter(icon, color),
    );
  }
}

class _TabIconPainter extends CustomPainter {
  final _TabIcon icon;
  final Color color;
  const _TabIconPainter(this.icon, this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final s = size.width / 24.0;
    canvas.scale(s, s);

    switch (icon) {
      case _TabIcon.shield:
        final path = Path()
          ..moveTo(12, 3)
          ..lineTo(20, 6)
          ..lineTo(20, 12)
          ..cubicTo(20, 16.5, 17, 20.5, 12, 22)
          ..cubicTo(7, 20.5, 4, 16.5, 4, 12)
          ..lineTo(4, 6)
          ..close();
        canvas.drawPath(path, paint);
        break;
      case _TabIcon.key:
        canvas.drawCircle(const Offset(8, 15), 4, paint);
        canvas.drawLine(const Offset(10.8, 12.2), const Offset(20, 3), paint);
        canvas.drawLine(const Offset(17, 6), const Offset(20, 9), paint);
        canvas.drawLine(const Offset(15, 8), const Offset(17, 10), paint);
        break;
      case _TabIcon.route:
        final route = Path()
          ..moveTo(4, 18)
          ..lineTo(10, 18)
          ..lineTo(14, 6)
          ..lineTo(20, 6);
        canvas.drawPath(route, paint);
        canvas.drawLine(const Offset(17, 3), const Offset(20, 6), paint);
        canvas.drawLine(const Offset(20, 6), const Offset(17, 9), paint);
        canvas.drawCircle(const Offset(4, 18), 1.4, paint);
        break;
      case _TabIcon.cog:
        canvas.drawCircle(const Offset(12, 12), 3, paint);
        for (var i = 0; i < 8; i++) {
          final angle = i * math.pi / 4;
          final c = math.cos(angle);
          final s = math.sin(angle);
          canvas.drawLine(
            Offset(12 + c * 5, 12 + s * 5),
            Offset(12 + c * 9, 12 + s * 9),
            paint,
          );
        }
        break;
    }
  }

  @override
  bool shouldRepaint(_TabIconPainter old) =>
      old.color != color || old.icon != icon;
}
