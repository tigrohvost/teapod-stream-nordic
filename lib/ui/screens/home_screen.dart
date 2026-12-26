import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app.dart';
import '../../core/interfaces/vpn_engine.dart';
import '../../core/models/vpn_config.dart';
import '../../core/models/vpn_stats.dart';
import '../../providers/app_info_provider.dart';
import '../../providers/config_provider.dart';
import '../../providers/ip_info_provider.dart';
import '../../providers/settings_provider.dart';
import '../../providers/vpn_provider.dart';
import '../theme/app_colors.dart';
import '../theme/app_theme.dart';
import '../widgets/live_sparkline.dart';
import '../widgets/pressable.dart';
import '../widgets/reconnect_banner.dart';
import '../widgets/server_picker_sheet.dart';
import 'logs_screen.dart';

class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Keep the mascot and controls out of the once-per-second stats rebuild.
    ref.watch(
      vpnProvider.select(
        (v) => (v.connectionState, v.error, v.appliedMode, v.appliedSource),
      ),
    );
    final vpn = ref.read(vpnProvider);
    final config = ref.watch(effectiveConfigProvider);
    final hasServers = ref.watch(
      configProvider.select((s) => s.value?.configs.isNotEmpty ?? false),
    );
    final t = Theme.of(context).extension<TeapodTokens>()!;
    void chooseServer() {
      if (hasServers) {
        showServerPicker(context, ref);
      } else {
        ref.read(tabIndexProvider.notifier).set(1);
      }
    }

    final hero = _HeroPanel(
      t: t,
      vpn: vpn,
      config: config,
      hasServers: hasServers,
      onChoose: chooseServer,
    );
    final metrics = _Metrics(
      t: t,
      config: config,
      hasServers: hasServers,
      onChoose: chooseServer,
      connected: vpn.isConnected,
      proxyOnly: vpn.isConnected && vpn.appliedMode == 'proxyOnly',
    );

    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            _HeaderStrip(t: t),
            Expanded(
              child: LayoutBuilder(
                builder: (context, box) {
                  // The tab bar and Android system insets have already been
                  // subtracted. A short window needs two panes, not a scroll view.
                  if (box.maxWidth >= 480 && box.maxHeight < 420) {
                    return Row(
                      children: [
                        Expanded(flex: 4, child: hero),
                        VerticalDivider(width: 1, color: t.line),
                        Expanded(flex: 5, child: metrics),
                      ],
                    );
                  }
                  // Preserve the plot even in a very short split-screen window.
                  if (box.maxHeight < 160) {
                    return Column(
                      children: [
                        Expanded(flex: 2, child: hero),
                        Expanded(
                          child: _Traffic(
                            t: t,
                            connected: vpn.isConnected,
                            proxyOnly:
                                vpn.isConnected &&
                                vpn.appliedMode == 'proxyOnly',
                          ),
                        ),
                      ],
                    );
                  }
                  final metricsHeight = (box.maxHeight * .45).clamp(
                    math.min(160.0, box.maxHeight * .60),
                    310.0,
                  );
                  return Column(
                    children: [
                      Expanded(child: hero),
                      SizedBox(
                        height: metricsHeight.toDouble(),
                        child: metrics,
                      ),
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _HeaderStrip extends ConsumerWidget {
  final TeapodTokens t;
  const _HeaderStrip({required this.t});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final version = ref.watch(appVersionProvider).value ?? 'v?';
    final pending = ref.watch(pendingReconnectProvider);
    return Container(
      height: 52,
      padding: const EdgeInsets.only(left: 16, right: 4),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: t.line)),
      ),
      child: Row(
        children: [
          Expanded(
            child: LayoutBuilder(
              builder: (context, box) {
                final room =
                    box.maxWidth / MediaQuery.textScalerOf(context).scale(12);
                return Row(
                  children: [
                    if (room > (version.length + 20) * .61)
                      Text(
                        'teapod.stream // ',
                        style: AppTheme.mono(size: 12, color: t.textMuted),
                      ),
                    Flexible(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          version,
                          style: AppTheme.mono(size: 12, color: t.text),
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
          if (pending && ref.watch(effectiveConfigProvider) != null)
            IconButton(
              tooltip: 'Переподключить и применить настройки',
              icon: Icon(Icons.sync, color: t.accentText),
              style: IconButton.styleFrom(backgroundColor: t.accentFade),
              onPressed: () => applyConnectionChanges(context, ref),
            ),
          IconButton(
            tooltip: 'Журнал подключения',
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => const LogsScreen(breadcrumbParent: 'home'),
              ),
            ),
            icon: Icon(Icons.receipt_long_outlined, size: 22, color: t.text),
          ),
        ],
      ),
    );
  }
}

void _showDetails(BuildContext context, String title, String detail) {
  showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      scrollable: true,
      title: Text(title),
      content: SelectableText(detail),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('Закрыть'),
        ),
      ],
    ),
  );
}

class _HeroPanel extends ConsumerWidget {
  final TeapodTokens t;
  final VpnState2 vpn;
  final VpnConfig? config;
  final bool hasServers;
  final VoidCallback onChoose;

  const _HeroPanel({
    required this.t,
    required this.vpn,
    required this.config,
    required this.hasServers,
    required this.onChoose,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hasConfig = config != null;
    final canToggle = vpn.isConnected || hasConfig;
    final status = _StateInfo(
      t: t,
      vpn: vpn,
      hasConfig: hasConfig,
      hasServers: hasServers,
    );
    final mode = switch (vpn.appliedMode) {
      'proxyOnly' => 'SOCKS-ПРОКСИ',
      'onlySelected' => 'VPN · ВЫБРАННЫЕ ПРИЛОЖЕНИЯ',
      'allExcept' => 'VPN · С ИСКЛЮЧЕНИЯМИ',
      'all' => 'VPN · ВСЕ ПРИЛОЖЕНИЯ',
      _ => 'VPN',
    };
    final power = _PowerCore(
      t: t,
      isConnected: vpn.isConnected,
      isBusy: vpn.isBusy,
      isBlocked: vpn.isBlocked,
      enabled: canToggle,
      hasServers: hasServers,
      onTap: canToggle
          ? () => ref.read(vpnProvider.notifier).toggle()
          : onChoose,
    );
    return Stack(
      alignment: Alignment.center,
      children: [
        _CornerTicks(t: t),
        Positioned.fill(
          child: LayoutBuilder(
            builder: (context, box) {
              final h = box.maxHeight;
              final line = MediaQuery.textScalerOf(context).scale(12);
              final horizontal = h < 150 + line * 5;
              if (horizontal) {
                return Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Row(
                    children: [
                      SizedBox.square(
                        dimension: math.min(h * .84, box.maxWidth * .27),
                        child: power,
                      ),
                      const SizedBox(width: 8),
                      Expanded(child: status),
                    ],
                  ),
                );
              }
              final gap = (h * .04).clamp(6.0, 22.0);
              return Padding(
                padding: EdgeInsets.symmetric(horizontal: 12, vertical: gap),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    _FitLine(
                      vpn.appliedSource == 'managed' && vpn.isConnected
                          ? '$mode · ПОДПИСКА'
                          : mode,
                      style: AppTheme.mono(
                        size: 12,
                        color: t.textMuted,
                        letterSpacing: 1.0,
                      ),
                    ),
                    SizedBox(height: gap),
                    Flexible(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(
                          maxHeight: 288,
                          maxWidth: 288,
                        ),
                        child: AspectRatio(aspectRatio: 1, child: power),
                      ),
                    ),
                    SizedBox(height: gap),
                    status,
                  ],
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _StateInfo extends ConsumerWidget {
  final TeapodTokens t;
  final VpnState2 vpn;
  final bool hasConfig;
  final bool hasServers;
  const _StateInfo({
    required this.t,
    required this.vpn,
    required this.hasConfig,
    required this.hasServers,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final failed =
        !vpn.isConnected &&
        !vpn.isBusy &&
        !vpn.isBlocked &&
        (vpn.error != null || vpn.connectionState == VpnState.error);
    final title = failed
        ? 'ОШИБКА'
        : switch (vpn.connectionState) {
            VpnState.awaitingPermission => 'РАЗРЕШЕНИЕ',
            VpnState.recovering => 'ВОССТАНОВЛЕНИЕ',
            VpnState.connecting => 'ПОДКЛЮЧЕНИЕ',
            VpnState.disconnecting => 'ОТКЛЮЧЕНИЕ',
            VpnState.blocked || VpnState.stopBlocked => 'БЛОКИРОВКА',
            VpnState.connected => 'ONLINE',
            _ => 'OFFLINE',
          };
    final color = vpn.isBlocked || failed
        ? t.dangerText
        : vpn.isConnected
        ? t.accentText
        : t.textDim;
    String caption;
    VoidCallback? action;
    String? actionLabel;
    IconData? icon;
    if (vpn.isBlocked || vpn.isConnecting) {
      caption = switch (vpn.connectionState) {
        VpnState.stopBlocked => 'Повторить остановку',
        VpnState.blocked => 'Трафик заблокирован · отключить',
        VpnState.awaitingPermission => 'Запрос Android · отменить',
        _ => 'Отменить подключение',
      };
      actionLabel = vpn.isConnecting ? 'отменить подключение' : 'отключить';
      action = () => ref.read(vpnProvider.notifier).disconnect();
      icon = Icons.close;
    } else if (failed || vpn.isConnected && vpn.error != null) {
      caption = vpn.error ?? 'Ошибка подключения';
      action = () => _showDetails(context, title, caption);
      icon = Icons.info_outline;
    } else if (vpn.isConnected) {
      final enabled = ref.watch(
        settingsProvider.select((s) => s.value?.ipLookupEnabled ?? false),
      );
      final ip = enabled ? ref.watch(ipInfoProvider) : null;
      if (ip == null) {
        caption = 'Нажмите, чтобы отключить';
      } else if (ip.isLoading) {
        caption = 'Определяем IP…';
      } else if (ip.hasError || ip.value == null) {
        // A failed metadata request says nothing about the VPN session.
        caption = 'Проверить IP';
        action = () => ref.invalidate(ipInfoProvider);
        icon = Icons.refresh;
      } else {
        final data = ip.requireValue!;
        caption = '${data.countryCode.toUpperCase()} · ${data.ip}';
        action = () => _showDetails(context, 'Внешний IP', caption);
      }
    } else if (vpn.isDisconnecting) {
      caption = 'Завершение сеанса…';
    } else if (!hasConfig) {
      caption = hasServers ? 'Выберите сервер' : 'Импорт по ссылке или QR-коду';
    } else {
      caption = 'Нажмите для подключения';
    }

    return LayoutBuilder(
      builder: (context, box) {
        final short = box.maxHeight < 120;
        final titleLine = _FitLine(
          title,
          style: AppTheme.sans(
            size: short ? 21 : 28,
            weight: FontWeight.w500,
            height: 1,
            color: color,
            letterSpacing: -.6,
          ),
        );
        final text = Text(
          caption,
          textAlign: TextAlign.center,
          maxLines: short ? 1 : 2,
          overflow: TextOverflow.ellipsis,
          style: AppTheme.mono(
            size: 12,
            height: 1.2,
            color: icon == null ? t.textDim : t.accentText,
          ),
        );
        final detail = Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (icon != null) ...[
              Icon(icon, size: 18, color: t.accentText),
              const SizedBox(width: 6),
            ],
            Flexible(child: text),
          ],
        );
        final content = Column(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (short) Flexible(child: titleLine) else titleLine,
            SizedBox(height: short ? 3 : 6),
            if (short) Flexible(child: detail) else detail,
          ],
        );
        if (action == null) return content;
        return Semantics(
          label: actionLabel ?? '$title. $caption',
          button: true,
          onTap: action,
          excludeSemantics: true,
          child: Pressable(
            onTap: action,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: content,
            ),
          ),
        );
      },
    );
  }
}

class _FitLine extends StatelessWidget {
  final String text;
  final TextStyle style;
  const _FitLine(this.text, {required this.style});

  @override
  Widget build(BuildContext context) => FittedBox(
    fit: BoxFit.scaleDown,
    child: Text(text, maxLines: 1, style: style),
  );
}

// ── Power core ────────────────────────────────────────────────────

class _PowerCore extends StatefulWidget {
  final TeapodTokens t;
  final bool isConnected;
  final bool isBusy;
  final bool isBlocked;
  final bool enabled;
  final bool hasServers;
  final VoidCallback onTap;

  const _PowerCore({
    required this.t,
    required this.isConnected,
    required this.isBusy,
    required this.isBlocked,
    required this.enabled,
    required this.hasServers,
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
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) => _buildCore(box.biggest.shortestSide),
  );

  Widget _buildCore(double outerSize) {
    final t = widget.t;
    final conn = widget.isConnected;
    final busy = widget.isBusy;
    final blocked = widget.isBlocked;
    final actionLabel = !widget.enabled
        ? (widget.hasServers ? 'выбрать сервер' : 'добавить конфигурацию')
        : blocked
        ? 'переподключить'
        : conn
        ? 'отключить'
        : (busy ? 'ожидание' : 'подключить');

    final coreSize = outerSize * .875;
    final innerSize = outerSize * .72;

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
                  width: outerSize * .92,
                  height: outerSize * .92,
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
                  padding: EdgeInsets.all(outerSize * .04),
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

class _Metrics extends ConsumerWidget {
  final TeapodTokens t;
  final VpnConfig? config;
  final bool hasServers;
  final bool connected;
  final bool proxyOnly;
  final VoidCallback onChoose;

  const _Metrics({
    required this.t,
    required this.config,
    required this.hasServers,
    required this.connected,
    required this.proxyOnly,
    required this.onChoose,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selected = config;
    final live = ref.watch(appliedServerProvider);
    final identity = ref.watch(
      vpnProvider.select((v) => v.appliedServerIdentity),
    );
    final different =
        connected &&
        (selected == null || selected.connectionIdentity != identity);
    final liveName =
        live?.name ??
        (identity == null ? 'сервер неизвестен' : 'сервер вне списка');
    final ping = selected?.hasFreshProbe(DateTime.now()) == true
        ? selected?.latencyMs
        : null;
    final name =
        selected?.name ??
        (hasServers ? 'Выбрать сервер' : 'Добавить конфигурацию');
    final managed = selected?.rawXrayConfig != null;
    final protocol = switch (selected?.protocol) {
      VpnProtocol.shadowsocks => 'SS',
      VpnProtocol.hysteria2 => 'HY2',
      _ => selected?.protocol.name.toUpperCase(),
    };
    return LayoutBuilder(
      builder: (context, box) {
        final line = MediaQuery.textScalerOf(context).scale(12);
        final serverHeight = (box.maxHeight * .28).clamp(
          different ? math.min(80.0, 18 + line * 2.7) : 48.0,
          80.0,
        );
        final showHint = serverHeight >= 16 + line * 2.8;
        final label = AppTheme.mono(size: 12, height: 1.15, color: t.textMuted);
        return Column(
          children: [
            Container(
              height: math.min(serverHeight.toDouble(), box.maxHeight * .5),
              decoration: BoxDecoration(
                border: Border.symmetric(horizontal: BorderSide(color: t.line)),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Semantics(
                      label: hasServers
                          ? 'сменить сервер'
                          : 'перейти к конфигурациям',
                      button: true,
                      child: Pressable(
                        onTap: onChoose,
                        child: Padding(
                          padding: EdgeInsets.symmetric(
                            horizontal: different ? 10 : 14,
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: different
                                    ? Column(
                                        mainAxisAlignment:
                                            MainAxisAlignment.center,
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Flexible(
                                            child: Text(
                                              'Сейчас · $liveName',
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: AppTheme.sans(
                                                size: 13,
                                                height: 1.1,
                                                weight: FontWeight.w600,
                                                color: t.text,
                                              ),
                                            ),
                                          ),
                                          const SizedBox(height: 3),
                                          Flexible(
                                            child: Text(
                                              selected == null
                                                  ? name
                                                  : 'Выбран · $name',
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: AppTheme.sans(
                                                size: 13,
                                                height: 1.1,
                                                color: t.accentText,
                                              ),
                                            ),
                                          ),
                                        ],
                                      )
                                    : Column(
                                        mainAxisAlignment:
                                            MainAxisAlignment.center,
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Flexible(
                                            child: Text(
                                              name,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: AppTheme.sans(
                                                size: 16,
                                                height: 1.1,
                                                weight: FontWeight.w600,
                                                color: t.text,
                                              ),
                                            ),
                                          ),
                                          if (showHint && selected != null) ...[
                                            const SizedBox(height: 4),
                                            Text(
                                              '${connected ? 'Сейчас' : 'Выбран'} · $protocol · ${selected.address}:${selected.port}',
                                              style: label,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                          ],
                                        ],
                                      ),
                              ),
                              if (!different || line <= 18) ...[
                                const SizedBox(width: 4),
                                Icon(
                                  Icons.chevron_right,
                                  size: 20,
                                  color: t.textDim,
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (managed && !different)
                    IconButton(
                      tooltip: 'Управляемая конфигурация',
                      icon: Icon(
                        Icons.info_outline,
                        size: 20,
                        color: t.accentText,
                      ),
                      onPressed: () => _showDetails(
                        context,
                        'Управляемая конфигурация',
                        'Маршруты и DNS применяются локально. TLS fingerprint задаёт подписка.',
                      ),
                    ),
                  if (different && selected != null)
                    SizedBox(
                      width: (box.maxWidth * .30).clamp(88.0, 135.0),
                      height: double.infinity,
                      child: TextButton(
                        style: TextButton.styleFrom(
                          backgroundColor: t.accentFade,
                          shape: const RoundedRectangleBorder(),
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                        ),
                        onPressed: () => applyConnectionChanges(context, ref),
                        child: _FitLine(
                          'Применить',
                          style: AppTheme.sans(
                            size: 13,
                            weight: FontWeight.w600,
                            color: t.accentText,
                          ),
                        ),
                      ),
                    )
                  else if (selected != null)
                    Container(
                      width: box.maxWidth * .27,
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      decoration: BoxDecoration(
                        border: Border(left: BorderSide(color: t.line)),
                      ),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          if (showHint) ...[
                            _FitLine('TCP-ПИНГ', style: label),
                            const SizedBox(height: 3),
                          ],
                          Flexible(
                            child: _FitLine(
                              ping == null ? '—' : '$ping мс',
                              style: AppTheme.mono(size: 15, color: t.text),
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
            Expanded(
              child: _Traffic(t: t, connected: connected, proxyOnly: proxyOnly),
            ),
          ],
        );
      },
    );
  }
}

class _Traffic extends ConsumerWidget {
  final TeapodTokens t;
  final bool connected;
  final bool proxyOnly;
  const _Traffic({
    required this.t,
    required this.connected,
    required this.proxyOnly,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final stats = ref.watch(vpnStatsProvider);
    final samples = proxyOnly
        ? const <double>[]
        : stats.speedHistory
              .map((s) => s.downloadSpeed / (1024 * 1024))
              .toList();
    final peak = samples.fold<double>(0, math.max);
    final peakStr = proxyOnly
        ? '—'
        : VpnStats.formatSpeed((peak * 1024 * 1024).round());
    final upTotal = proxyOnly ? '—' : VpnStats.formatBytes(stats.uploadBytes);
    final downTotal = proxyOnly
        ? '—'
        : VpnStats.formatBytes(stats.downloadBytes);
    final duration = proxyOnly
        ? '—'
        : VpnStats.formatDuration(stats.connectedDuration);
    final label = AppTheme.mono(size: 12, color: t.textMuted, height: 1.15);
    return LayoutBuilder(
      builder: (context, box) {
        final h = box.maxHeight;
        final line = MediaQuery.textScalerOf(context).scale(12);
        // Keep a useful plot area before spending height on extra labels.
        final full = h >= line * 6 + 60;
        final totals = h >= line * 3 + 44;
        final pad = full ? 14.0 : 10.0;

        Widget rate(bool upload) {
          final speed = connected
              ? (upload ? stats.uploadSpeedBps : stats.downloadSpeedBps)
              : 0;
          final value = proxyOnly ? '—' : VpnStats.formatSpeed(speed);
          final arrow = upload ? '↑' : '↓';
          return Expanded(
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: pad),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: upload
                    ? CrossAxisAlignment.start
                    : CrossAxisAlignment.end,
                children: [
                  if (full) ...[
                    _FitLine(upload ? '↑ ОТДАЧА' : '↓ ЗАГРУЗКА', style: label),
                    const SizedBox(height: 3),
                  ],
                  Flexible(
                    child: _FitLine(
                      full ? value : '$arrow $value',
                      style: AppTheme.mono(
                        size: full ? 19 : 15,
                        height: 1.15,
                        weight: FontWeight.w500,
                        color: t.text,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        }

        return Column(
          children: [
            if (h >= 68)
              SizedBox(
                height: full ? h * .36 : math.min(46.0, h * .36),
                child: Row(
                  children: [
                    rate(true),
                    VerticalDivider(width: 1, color: t.line),
                    rate(false),
                  ],
                ),
              ),
            Expanded(
              child: Container(
                padding: EdgeInsets.symmetric(
                  horizontal: pad,
                  vertical: full ? 8 : 3,
                ),
                decoration: BoxDecoration(
                  border: Border(top: BorderSide(color: t.line)),
                ),
                child: Column(
                  children: [
                    if (full || proxyOnly && h >= 80)
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Flexible(
                            child: _FitLine(
                              proxyOnly
                                  ? 'SOCKS · без статистики TUN'
                                  : 'ТРАФИК ↓',
                              style: label,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Flexible(
                            child: _FitLine('пик $peakStr', style: label),
                          ),
                        ],
                      ),
                    Expanded(
                      child: Padding(
                        padding: EdgeInsets.symmetric(vertical: full ? 6 : 2),
                        child: Semantics(
                          label: proxyOnly
                              ? 'Статистика TUN недоступна в режиме SOCKS-прокси'
                              : 'График загрузки, пик $peakStr',
                          child: LiveSparkline(
                            samples: samples.isEmpty ? const [0, 0] : samples,
                            color: connected && !proxyOnly
                                ? t.accent
                                : t.textMuted,
                          ),
                        ),
                      ),
                    ),
                    if (totals)
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Flexible(child: _FitLine('↑ $upTotal', style: label)),
                          const SizedBox(width: 12),
                          Flexible(child: _FitLine(duration, style: label)),
                          const SizedBox(width: 12),
                          Flexible(
                            child: _FitLine('↓ $downTotal', style: label),
                          ),
                        ],
                      ),
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}
