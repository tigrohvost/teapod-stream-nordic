import '../widgets/pressable.dart';
import '../../core/interfaces/vpn_engine.dart';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/models/routing_settings.dart';
import '../../core/models/vpn_stats.dart';
import '../../providers/vpn_provider.dart';
import '../../providers/config_provider.dart';
import '../../providers/ip_info_provider.dart';
import '../../providers/app_info_provider.dart';
import '../../providers/settings_provider.dart';
import '../theme/app_colors.dart';
import '../theme/app_theme.dart';
import '../../app.dart';
import '../widgets/live_sparkline.dart';
import '../widgets/reconnect_banner.dart';
import '../widgets/server_picker_sheet.dart';
import 'logs_screen.dart';

class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(
      vpnProvider.select(
        (v) => (v.connectionState, v.error, v.appliedMode, v.appliedSource),
      ),
    );
    final vpnState = ref.read(vpnProvider);
    final effectiveConfig = ref.watch(effectiveConfigProvider);
    final version = ref
        .watch(appVersionProvider)
        .maybeWhen(data: (v) => v, orElse: () => 'v?');
    final t = Theme.of(context).extension<TeapodTokens>()!;
    final canToggle = effectiveConfig != null;
    final pingMs = effectiveConfig?.hasFreshProbe(DateTime.now()) == true
        ? effectiveConfig?.latencyMs
        : null;

    final isConn = vpnState.isConnected;
    final isBusy = vpnState.isBusy;
    final stateCode = isConn ? '01' : (isBusy ? '02' : '00');

    final protoLabel = effectiveConfig != null
        ? _protoLabel(effectiveConfig.protocol)
        : '—';
    final serverHint = effectiveConfig != null
        ? '${effectiveConfig.address}:${effectiveConfig.port}'
        : '—';

    final isManaged = effectiveConfig?.rawXrayConfig != null;
    final routingDirection = ref.watch(
      settingsProvider.select(
        (s) => s.maybeWhen(
          data: (d) => d.routing.direction,
          orElse: () => RoutingDirection.global,
        ),
      ),
    );

    return Scaffold(
      body: SafeArea(
        child: SingleChildScrollView(
          child: Column(
            children: [
              _HeaderStrip(t: t, stateCode: stateCode, version: version),
              const ReconnectBanner(),
              _HeroPanel(
                t: t,
                vpnState: vpnState,
                protoLabel: protoLabel,
                pingMs: pingMs,
                canToggle: canToggle,
                onToggle: () => ref.read(vpnProvider.notifier).toggle(),
                // Без конфигов кнопка ведёт на вкладку «Конфиги»
                onDisabledTap: () => ref.read(tabIndexProvider.notifier).set(1),
              ),
              if (vpnState.appliedMode == 'proxyOnly' && isConn)
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text(
                    'Статистика TUN недоступна в режиме SOCKS-прокси',
                    textAlign: TextAlign.center,
                    style: AppTheme.mono(size: 10, color: t.textMuted),
                  ),
                ),
              Consumer(
                builder: (context, ref, child) {
                  final stats = ref.watch(vpnProvider.select((v) => v.stats));
                  return _MetricsGrid(
                    t: t,
                    stats: stats,
                    serverName: effectiveConfig?.name ?? '—',
                    serverHint: effectiveConfig != null
                        ? '$protoLabel · $serverHint'
                        : 'нет конфигурации',
                    isConnected: isConn && vpnState.appliedMode != 'proxyOnly',
                    // SOCKS-only has no TUN counters: show "—", not zeros.
                    statsAvailable:
                        !(isConn && vpnState.appliedMode == 'proxyOnly'),
                    pingMs: pingMs,
                    history: stats.speedHistory,
                    onServerTap: () => showServerPicker(context, ref),
                  );
                },
              ),
              if (isManaged) _ManagedWarning(t: t, direction: routingDirection),
            ],
          ),
        ),
      ),
    );
  }
}

// ── Header strip ──────────────────────────────────────────────────

class _HeaderStrip extends StatelessWidget {
  final TeapodTokens t;
  final String stateCode;
  final String version;
  const _HeaderStrip({
    required this.t,
    required this.stateCode,
    required this.version,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 6, 20, 6),
      width: double.infinity,
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: t.line, width: 1)),
      ),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        spacing: 12,
        runSpacing: 4,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(
            'teapod.stream // $version',
            style: AppTheme.mono(
              size: 10,
              color: t.textMuted,
              letterSpacing: 1,
            ),
          ),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'sys.state [$stateCode]',
                style: AppTheme.mono(
                  size: 10,
                  color: t.textMuted,
                  letterSpacing: 1,
                ),
              ),
              const SizedBox(width: 12),
              IconButton(
                tooltip: 'Журнал подключения',
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => const LogsScreen(breadcrumbParent: 'home'),
                  ),
                ),
                icon: Icon(
                  Icons.receipt_long_outlined,
                  size: 20,
                  color: t.textDim,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

// ── Hero panel ────────────────────────────────────────────────────

class _HeroPanel extends StatelessWidget {
  final TeapodTokens t;
  final VpnState2 vpnState;
  final String protoLabel;
  final int? pingMs;
  final bool canToggle;
  final VoidCallback onToggle;
  final VoidCallback onDisabledTap;

  const _HeroPanel({
    required this.t,
    required this.vpnState,
    required this.protoLabel,
    required this.pingMs,
    required this.canToggle,
    required this.onToggle,
    required this.onDisabledTap,
  });

  @override
  Widget build(BuildContext context) {
    final isConn = vpnState.isConnected;
    final isBusy = vpnState.isBusy;

    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: t.line, width: 1)),
      ),
      child: Stack(
        alignment: Alignment.center,
        children: [
          _CornerTicks(t: t),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
            child: Column(
              children: [
                Text(
                  '${vpnState.appliedMode == 'proxyOnly'
                      ? 'SOCKS-ПРОКСИ'
                      : vpnState.appliedMode == 'onlySelected'
                      ? 'VPN · ONLY'
                      : vpnState.appliedMode == 'allExcept'
                      ? 'VPN · EXCEPT'
                      : vpnState.appliedMode == 'all'
                      ? 'VPN · ВСЕ ПРИЛОЖЕНИЯ'
                      : 'ПОДКЛЮЧЕНИЕ'} · $protoLabel',
                  style: AppTheme.mono(
                    size: 10,
                    color: t.textMuted,
                    letterSpacing: 1.5,
                  ),
                ),
                if (vpnState.appliedSource == 'managed' && isConn)
                  Text(
                    'УПРАВЛЯЕМАЯ КОНФИГУРАЦИЯ',
                    style: AppTheme.mono(size: 9, color: t.textDim),
                  ),
                if (isConn && vpnState.error != null)
                  Text(
                    vpnState.error!,
                    textAlign: TextAlign.center,
                    style: AppTheme.mono(size: 10, color: t.danger),
                  ),
                const SizedBox(height: 20),
                _PowerCore(
                  t: t,
                  isConnected: isConn,
                  isBusy: isBusy,
                  isBlocked: vpnState.isBlocked,
                  enabled: canToggle,
                  onTap: canToggle ? onToggle : onDisabledTap,
                ),
                const SizedBox(height: 16),
                _StateInfo(t: t, vpnState: vpnState, pingMs: pingMs),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ── State info ────────────────────────────────────────────────────

class _StateInfo extends ConsumerWidget {
  final TeapodTokens t;
  final VpnState2 vpnState;
  final int? pingMs;

  const _StateInfo({required this.t, required this.vpnState, this.pingMs});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isConn = vpnState.isConnected;
    final isConnecting = vpnState.isConnecting;
    final isDisconnecting = vpnState.isDisconnecting;
    final isBlocked = vpnState.isBlocked;
    final ipAsync = ref.watch(ipInfoProvider);
    final hasConfig = ref.watch(effectiveConfigProvider) != null;

    final hasError =
        vpnState.error != null && !isConn && !vpnState.isBusy && !isBlocked;
    final stateWord = hasError
        ? 'ОШИБКА'
        : isBlocked
        ? 'BLOCKED'
        : isConn
        ? 'ONLINE'
        : (vpnState.connectionState == VpnState.awaitingPermission
              ? 'РАЗРЕШЕНИЕ'
              : vpnState.connectionState == VpnState.recovering
              ? 'ВОССТАНОВЛЕНИЕ'
              : isConnecting
              ? 'HANDSHAKE'
              : (isDisconnecting ? 'SHUTDOWN' : 'OFFLINE'));
    final stateColor = isBlocked || hasError
        ? t.danger
        : (isConn ? t.accentText : t.textDim);

    String subtitle;
    if (hasError) {
      subtitle = vpnState.error!;
    } else if (isBlocked) {
      subtitle = vpnState.connectionState == VpnState.stopBlocked
          ? 'Остановка ядра не завершена. Новый запуск заблокирован.'
          : 'kill switch · трафик заблокирован';
    } else if (isConn) {
      final ipStr =
          ipAsync.maybeWhen(data: (d) => d?.ip, orElse: () => null) ?? '—';
      final cc =
          ipAsync.maybeWhen(
            data: (d) => d?.countryCode.toLowerCase(),
            orElse: () => null,
          ) ??
          '—';
      subtitle = ipAsync.hasError
          ? 'VPN работает · внешний IP недоступен'
          : pingMs != null
          ? 'TCP ${pingMs}ms · $cc · $ipStr'
          : '$cc · $ipStr';
    } else if (isConnecting) {
      subtitle = vpnState.connectionState == VpnState.awaitingPermission
          ? 'ожидание разрешения Android…'
          : 'установка соединения…';
    } else if (isDisconnecting) {
      subtitle = 'завершение сеанса…';
    } else if (!hasConfig) {
      subtitle = 'нет конфигурации — добавьте';
    } else {
      subtitle = 'нажмите для подключения';
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Text(
          stateWord,
          style: AppTheme.sans(
            size: 28,
            weight: FontWeight.w500,
            color: stateColor,
            letterSpacing: -1,
            height: 1,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          subtitle,
          textAlign: TextAlign.center,
          style: AppTheme.mono(size: 11, color: t.textDim, letterSpacing: 0.5),
        ),
        if (isBlocked) ...[
          const SizedBox(height: 10),
          Pressable(
            onTap: () => ref.read(vpnProvider.notifier).disconnect(),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
              decoration: BoxDecoration(border: Border.all(color: t.danger)),
              child: Text(
                'ОТКЛЮЧИТЬ',
                style: AppTheme.mono(
                  size: 9,
                  color: t.danger,
                  letterSpacing: 1.5,
                ),
              ),
            ),
          ),
        ],
        // The power button is disabled while busy; without this a native
        // reconnect cycle (up to 30 s waiting for the network, then retries)
        // could not be stopped from the app.
        if (isConnecting) ...[
          const SizedBox(height: 10),
          Semantics(
            button: true,
            label: 'отменить подключение',
            excludeSemantics: true,
            onTap: () => ref.read(vpnProvider.notifier).disconnect(),
            child: Pressable(
              onTap: () => ref.read(vpnProvider.notifier).disconnect(),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 7,
                ),
                decoration: BoxDecoration(border: Border.all(color: t.line)),
                child: Text(
                  'ОТМЕНА',
                  style: AppTheme.mono(
                    size: 9,
                    color: t.textDim,
                    letterSpacing: 1.5,
                  ),
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

// ── Power core ────────────────────────────────────────────────────

class _PowerCore extends StatefulWidget {
  final TeapodTokens t;
  final bool isConnected;
  final bool isBusy;
  final bool isBlocked;
  final bool enabled;
  final VoidCallback onTap;

  const _PowerCore({
    required this.t,
    required this.isConnected,
    required this.isBusy,
    required this.isBlocked,
    required this.enabled,
    required this.onTap,
  });

  @override
  State<_PowerCore> createState() => _PowerCoreState();
}

class _PowerCoreState extends State<_PowerCore>
    with SingleTickerProviderStateMixin {
  late final AnimationController _spin;

  @override
  void initState() {
    super.initState();
    _spin = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1100),
    );
    // The arc is only in the tree while busy, but a repeating controller keeps
    // the ticker (and frame production) alive regardless — run it only when
    // there is something to spin.
    if (widget.isBusy) _spin.repeat();
  }

  @override
  void didUpdateWidget(covariant _PowerCore oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isBusy && !_spin.isAnimating) {
      _spin.repeat();
    } else if (!widget.isBusy && _spin.isAnimating) {
      _spin.stop();
    }
  }

  @override
  void dispose() {
    _spin.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.t;
    final conn = widget.isConnected;
    final busy = widget.isBusy;
    final blocked = widget.isBlocked;
    final actionLabel = !widget.enabled
        ? 'добавить конфигурацию'
        : blocked
        ? 'переподключить'
        : conn
        ? 'отключить'
        : (busy ? 'ожидание' : 'подключить');

    const coreSize = 220.0;
    const outerSize = coreSize + 32.0;
    const innerSize = coreSize - 44.0;

    return Semantics(
      label: actionLabel,
      button: true,
      enabled: !busy,
      child: Pressable(
        onTap: busy ? null : widget.onTap,
        shape: BoxShape.circle,
        child: SizedBox(
          width: outerSize,
          height: outerSize,
          child: Stack(
            alignment: Alignment.center,
            children: [
              // Outermost faint ring
              Container(
                width: outerSize,
                height: outerSize,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: blocked ? t.danger : (conn ? t.accentSoft : t.line),
                    width: 1,
                  ),
                ),
              ),
              // Spinning arc when connecting/disconnecting
              if (busy)
                SizedBox(
                  width: coreSize + 10,
                  height: coreSize + 10,
                  child: RotationTransition(
                    turns: _spin,
                    child: CustomPaint(painter: _SpinArcPainter(t.accent)),
                  ),
                ),
              // Main ring
              AnimatedContainer(
                duration: const Duration(milliseconds: 300),
                width: coreSize,
                height: coreSize,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: blocked ? t.danger : (conn ? t.accent : t.line),
                    width: 1,
                  ),
                  boxShadow: conn
                      ? [
                          BoxShadow(
                            color: t.accentSoft,
                            blurRadius: 60,
                            spreadRadius: 4,
                          ),
                        ]
                      : null,
                ),
              ),
              // Inner disk
              AnimatedContainer(
                duration: const Duration(milliseconds: 300),
                width: innerSize,
                height: innerSize,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: conn ? t.accent : t.line, width: 1),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(10),
                  child: ClipOval(
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        AnimatedOpacity(
                          duration: const Duration(milliseconds: 250),
                          opacity: 1,
                          child: ColorFiltered(
                            colorFilter: ColorFilter.mode(
                              conn
                                  ? Colors.white.withAlpha(0x24)
                                  : Colors.white.withAlpha(0x12),
                              BlendMode.plus,
                            ),
                            child: Image.asset(
                              t.palette.mascotAsset,
                              fit: BoxFit.cover,
                              excludeFromSemantics: true,
                            ),
                          ),
                        ),
                        AnimatedContainer(
                          duration: const Duration(milliseconds: 250),
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: conn
                                  ? t.accent.withAlpha(0xAA)
                                  : t.lineSoft,
                              width: conn ? 2 : 1,
                            ),
                            boxShadow: conn
                                ? [
                                    BoxShadow(
                                      color: t.accent.withAlpha(0x33),
                                      blurRadius: 18,
                                      spreadRadius: 2,
                                    ),
                                  ]
                                : null,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SpinArcPainter extends CustomPainter {
  final Color color;
  const _SpinArcPainter(this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(
      Rect.fromLTWH(0, 0, size.width, size.height),
      -math.pi / 2,
      math.pi * 1.5,
      false,
      paint,
    );
  }

  @override
  bool shouldRepaint(_SpinArcPainter old) => old.color != color;
}

// ── Corner ticks ──────────────────────────────────────────────────

class _CornerTicks extends StatelessWidget {
  final TeapodTokens t;
  const _CornerTicks({required this.t});

  @override
  Widget build(BuildContext context) {
    return Positioned.fill(
      child: IgnorePointer(
        child: Stack(
          children: [
            Positioned(
              top: 6,
              left: 6,
              child: _Tick(color: t.textMuted, corner: _TickCorner.tl),
            ),
            Positioned(
              top: 6,
              right: 6,
              child: _Tick(color: t.textMuted, corner: _TickCorner.tr),
            ),
            Positioned(
              bottom: 6,
              left: 6,
              child: _Tick(color: t.textMuted, corner: _TickCorner.bl),
            ),
            Positioned(
              bottom: 6,
              right: 6,
              child: _Tick(color: t.textMuted, corner: _TickCorner.br),
            ),
          ],
        ),
      ),
    );
  }
}

enum _TickCorner { tl, tr, bl, br }

class _Tick extends StatelessWidget {
  final Color color;
  final _TickCorner corner;
  const _Tick({required this.color, required this.corner});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 8,
      height: 8,
      child: CustomPaint(painter: _TickPainter(color, corner)),
    );
  }
}

class _TickPainter extends CustomPainter {
  final Color color;
  final _TickCorner corner;
  const _TickPainter(this.color, this.corner);

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = color
      ..strokeWidth = 1
      ..style = PaintingStyle.stroke;
    final w = size.width;
    final h = size.height;
    switch (corner) {
      case _TickCorner.tl:
        canvas.drawLine(Offset.zero, Offset(w, 0), p);
        canvas.drawLine(Offset.zero, Offset(0, h), p);
      case _TickCorner.tr:
        canvas.drawLine(Offset(0, 0), Offset(w, 0), p);
        canvas.drawLine(Offset(w, 0), Offset(w, h), p);
      case _TickCorner.bl:
        canvas.drawLine(Offset(0, h), Offset(w, h), p);
        canvas.drawLine(Offset(0, 0), Offset(0, h), p);
      case _TickCorner.br:
        canvas.drawLine(Offset(0, h), Offset(w, h), p);
        canvas.drawLine(Offset(w, 0), Offset(w, h), p);
    }
  }

  @override
  bool shouldRepaint(_TickPainter old) => old.color != color;
}

// ── Metrics grid ──────────────────────────────────────────────────

class _MetricsGrid extends StatelessWidget {
  final TeapodTokens t;
  final VpnStats stats;
  final String serverName;
  final String serverHint;
  final bool isConnected;
  final bool statsAvailable;
  final int? pingMs;
  final List<SpeedPoint> history;
  final VoidCallback onServerTap;

  const _MetricsGrid({
    required this.t,
    required this.stats,
    required this.serverName,
    required this.serverHint,
    required this.isConnected,
    this.statsAvailable = true,
    required this.pingMs,
    required this.history,
    required this.onServerTap,
  });

  String _bitrateValue(int bps) =>
      statsAvailable ? VpnStats.formatSpeed(bps).split(' ').first : '—';
  String? _bitrateUnit(int bps) =>
      statsAvailable ? VpnStats.formatSpeed(bps).split(' ').last : null;

  @override
  Widget build(BuildContext context) {
    final upSpeed = isConnected ? stats.uploadSpeedBps : 0;
    final downSpeed = isConnected ? stats.downloadSpeedBps : 0;

    final sparkSamples = history
        .map((s) => s.downloadSpeed / (1024.0 * 1024.0))
        .toList();
    final peakDown = sparkSamples.fold<double>(0, (m, v) => v > m ? v : m);

    final pingStr = pingMs != null ? '$pingMs' : '—';

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: Semantics(
                  label: 'сменить сервер',
                  button: true,
                  child: Pressable(
                    onTap: onServerTap,
                    child: _MetricCell(
                      t: t,
                      label: 'Сервер',
                      value: serverName,
                      hint: serverHint,
                      borderRight: true,
                      compactValue: true,
                      chevron: true,
                    ),
                  ),
                ),
              ),
              Expanded(
                child: _MetricCell(
                  t: t,
                  label: 'Пинг',
                  value: pingStr,
                  unit: pingMs != null ? 'ms' : null,
                  alignRight: true,
                ),
              ),
            ],
          ),
        ),
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: _MetricCell(
                  t: t,
                  label: '↑ Отдача',
                  value: _bitrateValue(upSpeed),
                  unit: _bitrateUnit(upSpeed),
                  borderRight: true,
                ),
              ),
              Expanded(
                child: _MetricCell(
                  t: t,
                  label: '↓ Загрузка',
                  value: _bitrateValue(downSpeed),
                  unit: _bitrateUnit(downSpeed),
                  alignRight: true,
                ),
              ),
            ],
          ),
        ),
        _SparklineRow(
          t: t,
          stats: stats,
          samples: sparkSamples,
          peakMbps: peakDown,
          available: statsAvailable,
        ),
      ],
    );
  }
}

// ── Managed config warning ────────────────────────────────────────

class _ManagedWarning extends StatelessWidget {
  final TeapodTokens t;
  final RoutingDirection direction;

  const _ManagedWarning({required this.t, required this.direction});

  @override
  Widget build(BuildContext context) {
    const detail =
        'Маршруты и DNS применяются локально · TLS fingerprint управляется подпиской';
    final warning = t.palette == AppPalette.nord
        ? AppColors.accentOrange
        : t.warning;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: t.line, width: 1)),
      ),
      child: RichText(
        text: TextSpan(
          style: AppTheme.mono(
            size: 10,
            color: t.textMuted,
            letterSpacing: 0.5,
          ),
          children: [
            TextSpan(
              text: '[managed] ',
              style: AppTheme.mono(
                size: 10,
                color: warning,
                letterSpacing: 0.5,
              ),
            ),
            TextSpan(text: detail),
          ],
        ),
      ),
    );
  }
}

class _MetricCell extends StatelessWidget {
  final TeapodTokens t;
  final String label;
  final String value;
  final String? unit;
  final String? hint;
  final bool borderRight;
  final bool alignRight;

  /// Компактный текст значения (для имени сервера вместо цифр).
  final bool compactValue;
  final bool chevron;

  const _MetricCell({
    required this.t,
    required this.label,
    required this.value,
    this.unit,
    this.hint,
    this.borderRight = false,
    this.alignRight = false,
    this.compactValue = false,
    this.chevron = false,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      clipBehavior: Clip.hardEdge,
      decoration: BoxDecoration(
        border: Border(
          top: BorderSide(color: t.line, width: 1),
          right: borderRight
              ? BorderSide(color: t.line, width: 1)
              : BorderSide.none,
        ),
      ),
      child: Column(
        crossAxisAlignment: alignRight
            ? CrossAxisAlignment.end
            : CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(
            label.toUpperCase(),
            style: AppTheme.mono(
              size: 10,
              color: t.textMuted,
              letterSpacing: 1,
            ),
          ),
          const SizedBox(height: 3),
          Row(
            mainAxisAlignment: alignRight
                ? MainAxisAlignment.end
                : MainAxisAlignment.start,
            crossAxisAlignment: compactValue
                ? CrossAxisAlignment.center
                : CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Flexible(
                child: Text(
                  value,
                  overflow: TextOverflow.ellipsis,
                  style: compactValue
                      ? AppTheme.sans(
                          size: 15,
                          weight: FontWeight.w500,
                          color: t.text,
                          letterSpacing: -0.3,
                        )
                      : AppTheme.mono(
                          size: 20,
                          weight: FontWeight.w500,
                          color: t.text,
                          letterSpacing: -0.5,
                        ),
                ),
              ),
              if (unit != null) ...[
                const SizedBox(width: 4),
                Text(unit!, style: AppTheme.mono(size: 9, color: t.textDim)),
              ],
              if (chevron) ...[
                const SizedBox(width: 6),
                Text('›', style: AppTheme.mono(size: 14, color: t.textDim)),
              ],
            ],
          ),
          if (hint != null) ...[
            const SizedBox(height: 2),
            Text(
              hint!,
              maxLines: 1,
              style: AppTheme.mono(size: 9, color: t.textMuted),
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ],
      ),
    );
  }
}

// ── Sparkline row ─────────────────────────────────────────────────

class _SparklineRow extends StatelessWidget {
  final TeapodTokens t;
  final VpnStats stats;
  final List<double> samples;
  final double peakMbps;
  final bool available;

  const _SparklineRow({
    required this.t,
    required this.stats,
    required this.samples,
    required this.peakMbps,
    this.available = true,
  });

  @override
  Widget build(BuildContext context) {
    final upTotal = available ? VpnStats.formatBytes(stats.uploadBytes) : '—';
    final downTotal = available
        ? VpnStats.formatBytes(stats.downloadBytes)
        : '—';
    final duration = available
        ? VpnStats.formatDuration(stats.connectedDuration)
        : '—';
    final peakStr = available
        ? VpnStats.formatSpeed((peakMbps * 1024 * 1024).round())
        : '—';

    return Container(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 10),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: t.line, width: 1)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: 16,
            runSpacing: 4,
            children: [
              Text(
                'ТРАФИК — LIVE',
                style: AppTheme.mono(
                  size: 10,
                  color: t.textMuted,
                  letterSpacing: 1,
                ),
              ),
              Text(
                'пик $peakStr',
                style: AppTheme.mono(size: 10, color: t.textDim),
              ),
            ],
          ),
          const SizedBox(height: 6),
          LiveSparkline(
            samples: samples.isEmpty ? List.filled(80, 0.0) : samples,
            color: t.accent,
          ),
          const SizedBox(height: 8),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 16,
            runSpacing: 4,
            children: [
              Text(
                '↑ $upTotal',
                style: AppTheme.mono(
                  size: 10,
                  color: t.textMuted,
                  letterSpacing: 1,
                ),
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _ClockIcon(color: t.textMuted, size: 10),
                  const SizedBox(width: 5),
                  Text(
                    duration,
                    style: AppTheme.mono(
                      size: 10,
                      color: t.textMuted,
                      letterSpacing: 1,
                    ),
                  ),
                ],
              ),
              Text(
                '↓ $downTotal',
                style: AppTheme.mono(
                  size: 10,
                  color: t.textMuted,
                  letterSpacing: 1,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

// ── Clock icon ────────────────────────────────────────────────────

class _ClockIcon extends StatelessWidget {
  final Color color;
  final double size;
  const _ClockIcon({required this.color, required this.size});

  @override
  Widget build(BuildContext context) =>
      CustomPaint(size: Size(size, size), painter: _ClockPainter(color));
}

class _ClockPainter extends CustomPainter {
  final Color color;
  const _ClockPainter(this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = color
      ..strokeWidth = 1
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    final c = Offset(size.width / 2, size.height / 2);
    final r = size.width / 2 - 0.5;
    canvas.drawCircle(c, r, p);
    canvas.drawLine(c, c + Offset(-r * 0.35, -r * 0.5), p);
    canvas.drawLine(c, c + Offset(0, -r * 0.65), p);
  }

  @override
  bool shouldRepaint(_ClockPainter old) => old.color != color;
}

// ── Helpers ───────────────────────────────────────────────────────

String _protoLabel(dynamic proto) {
  final s = proto.toString().split('.').last.toLowerCase();
  switch (s) {
    case 'vless':
      return 'VLESS';
    case 'vmess':
      return 'VMESS';
    case 'trojan':
      return 'TROJAN';
    case 'shadowsocks':
      return 'SS';
    case 'hysteria2':
      return 'HY2';
    default:
      return s.toUpperCase();
  }
}
