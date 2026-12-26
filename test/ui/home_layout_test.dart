import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:teapodstream/app.dart';
import 'package:teapodstream/core/constants/app_constants.dart';
import 'package:teapodstream/core/interfaces/vpn_engine.dart';
import 'package:teapodstream/core/models/vpn_config.dart';
import 'package:teapodstream/core/models/vpn_stats.dart';
import 'package:teapodstream/ui/widgets/live_sparkline.dart';
import 'package:teapodstream/core/services/deeplink_router.dart';
import 'package:teapodstream/core/services/import_service.dart';
import 'package:teapodstream/protocols/xray/vless_parser.dart';
import 'package:teapodstream/core/services/settings_service.dart';
import 'package:teapodstream/providers/app_info_provider.dart';
import 'package:teapodstream/providers/config_provider.dart';
import 'package:teapodstream/providers/ip_info_provider.dart';
import 'package:teapodstream/providers/profile_provider.dart';
import 'package:teapodstream/providers/settings_provider.dart';
import 'package:teapodstream/providers/vpn_provider.dart';
import 'package:teapodstream/ui/screens/home_screen.dart';
import 'package:teapodstream/ui/screens/add_config_screen.dart';
import 'package:teapodstream/ui/screens/configs_screen.dart';
import 'package:teapodstream/ui/screens/routing_screen.dart';
import 'package:teapodstream/ui/screens/settings_screen.dart';
import 'package:teapodstream/ui/screens/network_settings_screen.dart';
import 'package:teapodstream/ui/theme/app_colors.dart';
import 'package:teapodstream/ui/theme/app_theme.dart';
import 'package:teapodstream/ui/theme/app_text_scaler.dart';

class _Vpn extends VpnNotifier {
  _Vpn(this.initial);
  final VpnState2 initial;
  @override
  VpnState2 build() => initial;
  @override
  Future<void> disconnect() async =>
      state = state.copyWith(connectionState: VpnState.disconnected);

  @override
  Future<VpnState?> syncNativeState() async => state.connectionState;
  @override
  Future<void> pingStaleConfigs() async {}
}

class _AutoVpn extends _Vpn {
  _AutoVpn(super.initial);
  int starts = 0;

  @override
  Future<void> connect() async {
    starts++;
  }
}

class _StartupSettings extends SettingsNotifier {
  @override
  Future<AppSettings> build() async =>
      const AppSettings(autoConnect: true, ipLookupEnabled: false);
}

class _AutoConfigs extends ConfigNotifier {
  _AutoConfigs(this.items);
  final List<VpnConfig> items;
  @override
  Future<ConfigState> build() async {
    await Future<void>.delayed(const Duration(milliseconds: 30));
    return ConfigState(configs: items, activeSubscriptionId: 'auto');
  }
}

class _Settings extends SettingsNotifier {
  _Settings(this.enabled);
  final bool enabled;
  @override
  Future<AppSettings> build() async => AppSettings(ipLookupEnabled: enabled);
}

class _IpInfo extends IpInfoNotifier {
  _IpInfo(this.lookup);
  final Future<IpInfo?> Function()? lookup;
  @override
  Future<IpInfo?> build() => lookup?.call() ?? Future.value();
}

class _Configs extends ConfigNotifier {
  _Configs([this.items = const []]);
  final List<VpnConfig> items;
  @override
  Future<ConfigState> build() async => ConfigState(configs: items);
}

class _Profiles extends ProfileNotifier {
  @override
  Future<ProfileState> build() async =>
      const ProfileState(profiles: [], activeProfileId: '');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  setUpAll(() async {
    GoogleFonts.config.allowRuntimeFetching = false;
    // Use the real bundled typography, including Cyrillic, in layout checks.
    for (final weight in [
      FontWeight.w400,
      FontWeight.w500,
      FontWeight.w600,
      FontWeight.w700,
    ]) {
      AppTheme.mono(weight: weight);
      AppTheme.sans(weight: weight);
    }
    await GoogleFonts.pendingFonts();
    await (FontLoader(
      'MaterialIcons',
    )..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
  });

  ProviderScope withOverrides(
    Widget child, {
    VpnState2 vpn = const VpnState2(),
    VpnConfig? selected,
    VpnConfig? other,
    bool pending = false,
    bool enabled = true,
    Future<IpInfo?> Function()? lookup,
  }) {
    return ProviderScope(
      overrides: [
        vpnProvider.overrideWith(() => _Vpn(vpn)),
        settingsProvider.overrideWith(() => _Settings(enabled)),
        ipInfoProvider.overrideWith(() => _IpInfo(lookup)),
        configProvider.overrideWith(() => _Configs([?selected, ?other])),
        profileProvider.overrideWith(_Profiles.new),
        effectiveConfigProvider.overrideWith((ref) => selected),
        pendingReconnectProvider.overrideWith((ref) => pending),
        appVersionProvider.overrideWith((ref) async => 'v1.6.19-phone'),
      ],
      child: child,
    );
  }

  void setPhoneSize(
    WidgetTester tester, {
    double width = 360,
    double height = 800,
  }) {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = Size(width, height);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  Future<void> pumpScreen(
    WidgetTester tester, {
    double scale = 1,
    Brightness brightness = Brightness.dark,
    VpnState2 vpn = const VpnState2(),
    Widget screen = const HomeScreen(),
    double keyboard = 0,
    double width = 360,
    double height = 800,
    VpnConfig? selected,
    VpnConfig? other,
    bool pending = false,
    bool enabled = true,
    Future<IpInfo?> Function()? lookup,
  }) async {
    setPhoneSize(tester, width: width, height: height);
    await tester.pumpWidget(
      withOverrides(
        MaterialApp(
          theme: AppTheme.build(brightness, AppColors.accentCyan),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: TextScaler.linear(scale),
              viewInsets: EdgeInsets.only(bottom: keyboard),
            ),
            child: child!,
          ),
          home: RepaintBoundary(key: const Key('capture'), child: screen),
        ),
        vpn: vpn,
        pending: pending,
        enabled: enabled,
        lookup: lookup,
        selected: selected,
        other: other,
      ),
    );
    await tester.runAsync(
      () => precacheImage(
        const AssetImage('assets/brave_opossum.png'),
        tester.element(find.byKey(const Key('capture'))),
      ),
    );
    if (vpn.isBusy || vpn.isConnected) {
      await tester.pump(const Duration(milliseconds: 400));
    } else {
      await tester.pumpAndSettle();
    }
  }

  Future<void> capture(WidgetTester tester, String name) async {
    const path = String.fromEnvironment('REVIEW_SCREENSHOTS');
    if (path.isEmpty) return;
    final boundary = tester.renderObject<RenderRepaintBoundary>(
      find.byKey(const Key('capture')),
    );
    await tester.runAsync(() async {
      final rendered = await boundary.toImage(pixelRatio: 2);
      final data = await rendered.toByteData(format: ui.ImageByteFormat.png);
      await Directory(path).create(recursive: true);
      await File('$path/$name.png').writeAsBytes(data!.buffer.asUint8List());
      rendered.dispose();
    });
  }

  testWidgets(
    'configuration menu copies connection links including managed JSON',
    (tester) async {
      SharedPreferences.setMockInitialValues({'cfg_hide_groups': true});
      const original = 'trojan://fixture@copy.example.test:443#URI-fixture';
      const managedJson =
          '{"outbounds":[{"tag":"proxy","protocol":"trojan",'
          '"settings":{"servers":[{"address":"managed.example.test","port":443,'
          '"password":"fixture"}]}},{"tag":"direct","protocol":"freedom"}]}';
      final ordinary = VlessParser.parseUri(original)!;
      final managed = VpnConfig.fromJson({
        ...ordinary.toJson(),
        'id': 'managed-fixture',
        'name': 'JSON fixture',
        'rawUri': null,
        'rawXrayConfig': managedJson,
      });
      final writes = <String>[];
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          writes.add((call.arguments as Map)['text'] as String);
        }
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );

      Future<String> copyFromMenu(VpnConfig config) async {
        writes.clear();
        await tester.pumpWidget(const SizedBox.shrink());
        await pumpScreen(
          tester,
          screen: const ConfigsScreen(),
          selected: config,
        );
        await tester.tap(find.byIcon(Icons.more_vert));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Копировать URL'));
        await tester.pumpAndSettle();
        return writes.single;
      }

      expect(await copyFromMenu(ordinary), original);
      final copied = await copyFromMenu(managed);
      final bundle = DeeplinkRouter.parse(copied)!.connectionsBundle!;
      expect(bundle.configs.single.rawXrayConfig, managedJson);
      expect(bundle.subscriptions, isEmpty);
      expect(find.text('Ссылка Teapod скопирована'), findsOneWidget);
      final plan = await ImportService().prepare(bundle);
      final (imported, result) = ImportService.apply(ConfigState(), plan);
      expect(result.addedConfigs, 1);
      expect(imported.standaloneConfigs.single.rawXrayConfig, managedJson);
    },
  );

  testWidgets('appearance switches mascots and restores the selected palette', (
    tester,
  ) async {
    setPhoneSize(tester);
    final nordAccent = AppColors.accentGreen.toARGB32();
    SharedPreferences.setMockInitialValues({'accent_color': nordAccent});
    final messenger = tester.binding.defaultBinaryMessenger;
    for (final channel in [
      const MethodChannel(AppConstants.methodChannel),
      const MethodChannel('${AppConstants.methodChannel}/events'),
    ]) {
      messenger.setMockMethodCallHandler(channel, (_) async => null);
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    }

    Future<void> pumpApp() async {
      await tester.pumpWidget(
        withOverrides(
          const RepaintBoundary(key: Key('capture'), child: TeapodApp()),
        ),
      );
      await tester.pumpAndSettle();
    }

    Future<void> tapLabel(String label) async {
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
    }

    Future<void> checkHome(AppPalette palette, Brightness brightness) async {
      final context = tester.element(find.byType(HomeScreen));
      final theme = Theme.of(context);
      expect(theme.brightness, brightness);
      expect(theme.extension<TeapodTokens>()!.palette, palette);
      final images = tester.widgetList<Image>(find.byType(Image));
      expect(images.map((image) => (image.image as AssetImage).assetName), [
        palette.mascotAsset,
      ]);
      await tester.runAsync(
        () => precacheImage(AssetImage(palette.mascotAsset), context),
      );
      await tester.pumpAndSettle();
    }

    await pumpApp();
    await checkHome(AppPalette.nord, Brightness.dark);
    await tapLabel('НАСТРОЙКИ');
    await tapLabel('Розовая');
    await capture(tester, 'settings-pink-dark');
    await tapLabel('VPN');
    await checkHome(AppPalette.pink, Brightness.dark);
    await capture(tester, 'home-pink-dark');

    await tapLabel('НАСТРОЙКИ');
    await tapLabel('СВЕТЛАЯ');
    await tester.pumpWidget(const SizedBox.shrink());
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload();
    await pumpApp();
    await checkHome(AppPalette.pink, Brightness.light);
    await capture(tester, 'home-pink-light');

    await tapLabel('НАСТРОЙКИ');
    await tapLabel('Nord');
    await tapLabel('VPN');
    await checkHome(AppPalette.nord, Brightness.light);
    expect(prefs.getInt('accent_color'), nordAccent);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  for (final width in [320.0, 360.0]) {
    for (final brightness in Brightness.values) {
      for (final scale in [1.0, 1.5, 2.0]) {
        testWidgets(
          'home fits ${width}px at scale $scale in ${brightness.name}',
          (tester) async {
            await pumpScreen(
              tester,
              brightness: brightness,
              scale: scale,
              width: width,
            );
            expect(tester.takeException(), isNull);
            if (width == 360) {
              await capture(tester, 'home-${brightness.name}-$scale');
            }
          },
        );
      }
    }
  }

  final a = VlessParser.parseUri('trojan://test@a.example.test:443#Oslo')!;
  final b = VlessParser.parseUri('trojan://test@b.example.test:443#Riga')!;

  for (final (phase, empty, expected) in [
    (VpnState.disconnected, false, 1),
    (VpnState.disconnected, true, 0),
    (VpnState.connected, false, 0),
    (VpnState.connecting, false, 0),
    (VpnState.blocked, false, 0),
    (VpnState.stopBlocked, false, 0),
  ]) {
    testWidgets('startup with AUTO, $phase, empty=$empty', (tester) async {
      setPhoneSize(tester);
      final vpn = _AutoVpn(VpnState2(connectionState: phase));
      final messenger = tester.binding.defaultBinaryMessenger;
      for (final channel in [
        const MethodChannel(AppConstants.methodChannel),
        const MethodChannel('${AppConstants.methodChannel}/events'),
      ]) {
        messenger.setMockMethodCallHandler(channel, (_) async => null);
        addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      }
      final items = [
        if (!empty)
          VpnConfig.fromJson({
            ...a.toJson(),
            'subscriptionId': 'auto',
            'probeStatus': 'failed',
          }),
      ];
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            vpnProvider.overrideWith(() => vpn),
            configProvider.overrideWith(() => _AutoConfigs(items)),
            settingsProvider.overrideWith(_StartupSettings.new),
            profileProvider.overrideWith(_Profiles.new),
          ],
          child: const TeapodApp(),
        ),
      );
      expect(vpn.starts, 0);
      await tester.pump(const Duration(milliseconds: 60));
      await tester.pump(const Duration(milliseconds: 400));
      expect(vpn.starts, expected);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  for (final scale in [1.0, 2.0]) {
    testWidgets('live and selected server stay separate at scale $scale', (
      tester,
    ) async {
      await pumpScreen(
        tester,
        width: 320,
        height: 460,
        scale: scale,
        vpn: VpnState2(
          connectionState: VpnState.connected,
          appliedServerIdentity: a.connectionIdentity,
        ),
        selected: b,
        other: a,
      );
      await tester.pump();
      expect(find.text('Сейчас · Oslo'), findsOneWidget);
      expect(find.text('Выбран · Riga'), findsOneWidget);
      expect(find.text('Применить').hitTestable(), findsOneWidget);
      expect(find.byType(Scrollable), findsNothing);
      expect(
        find.byTooltip('Журнал подключения').hitTestable(),
        findsOneWidget,
      );
      expect(find.byType(LiveSparkline), findsOneWidget);
      await capture(tester, 'home-change-server-$scale');
      await tester.tap(find.text('Применить'));
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.text('Сменить сервер?'), findsOneWidget);
      await tester.tap(find.text('Отмена'));
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.text('ONLINE'), findsOneWidget);
    });
  }

  for (final missing in [false, true]) {
    testWidgets(
      'unidentified and removed servers are not inferred from selection ($missing)',
      (tester) async {
        await pumpScreen(
          tester,
          vpn: VpnState2(
            connectionState: VpnState.connected,
            appliedServerIdentity: missing ? a.connectionIdentity : null,
          ),
          selected: b,
        );
        expect(
          find.text(
            missing
                ? 'Сейчас · сервер вне списка'
                : 'Сейчас · сервер неизвестен',
          ),
          findsOneWidget,
        );
        expect(find.text('Выбран · Riga'), findsOneWidget);
        expect(
          find.bySemanticsLabel('отключить').hitTestable(),
          findsOneWidget,
        );
      },
    );
  }

  for (final scale in [1.0, 1.5, 2.0]) {
    for (final size in [
      const Size(320, 460),
      const Size(360, 640),
      const Size(640, 216),
    ]) {
      testWidgets('switch confirmation and picker $size $scale', (
        tester,
      ) async {
        final selected = b.copyWith(
          name: 'Альтернативный сервер с очень длинным названием',
        );
        final live = a.copyWith(
          name: 'Действующий сервер с очень длинным названием',
        );
        await pumpScreen(
          tester,
          width: size.width,
          height: size.height,
          scale: scale,
          selected: selected,
          other: live,
          vpn: VpnState2(
            connectionState: VpnState.connected,
            appliedServerIdentity: live.connectionIdentity,
          ),
        );
        await tester.pump();
        expect(find.text('Применить').hitTestable(), findsOneWidget);
        await tester.tap(find.text('Применить'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
        expect(find.text('Переключить').hitTestable(), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.tap(find.text('Отмена'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
        await tester.tap(find.textContaining('Сейчас · Действующий'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
        expect(find.text('Выбор сервера'), findsOneWidget);
        await tester.scrollUntilVisible(
          find.text(live.name),
          50,
          scrollable: find.byType(Scrollable).last,
        );
        await tester.pump();
        expect(find.bySemanticsLabel(RegExp('Текущий сервер')), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
      testWidgets('switch from configurations $size $scale', (tester) async {
        SharedPreferences.setMockInitialValues({'cfg_hide_groups': true});
        await pumpScreen(
          tester,
          width: size.width,
          height: size.height,
          scale: scale,
          screen: const ConfigsScreen(),
          selected: b,
          other: a,
          vpn: VpnState2(
            connectionState: VpnState.connected,
            appliedServerIdentity: a.connectionIdentity,
          ),
        );
        await tester.pump();
        expect(find.text('Сейчас · Oslo'), findsOneWidget);
        expect(find.text('Выбран · Riga'), findsOneWidget);
        expect(find.text('Применить').hitTestable(), findsOneWidget);
        expect(
          find.byTooltip('Добавить конфигурацию').hitTestable(),
          findsOneWidget,
        );
        expect(find.text('Riga').hitTestable(), findsOneWidget);
        expect(tester.takeException(), isNull);
        if (size.width == 320) {
          await capture(tester, 'configs-selection-$scale');
        }
      });
    }
  }

  final longConfig =
      VlessParser.parseUri('trojan://fixture@owned.example.test:443')!.copyWith(
        name:
            'Очень длинное название тестового подключения • сервер для проверки интерфейса',
      );
  for (final size in const [
    Size(320, 460), // phone minus Android insets and the bottom tab bar
    Size(360, 640),
    Size(412, 800),
    Size(640, 216), // small landscape content area
    Size(800, 300),
  ]) {
    for (final scale in [1.0, 2.0]) {
      testWidgets('home keeps both edges visible at $size × $scale', (
        tester,
      ) async {
        final selected = VpnConfig.fromJson({
          ...longConfig.toJson(),
          'rawXrayConfig': '{"outbounds":[{"protocol":"vless"}]}',
        });
        await pumpScreen(
          tester,
          width: size.width,
          height: size.height,
          scale: scale,
          selected: selected,
          pending: true,
          vpn: VpnState2(
            connectionState: VpnState.connected,
            appliedMode: 'allExcept',
            appliedServerIdentity: selected.connectionIdentity,
            appliedSource: 'managed',
            stats: VpnStats(
              uploadSpeedBps: 152300,
              downloadSpeedBps: 1700000,
              uploadBytes: 500032,
              downloadBytes: 201300200,
              connectedDuration: const Duration(minutes: 32, seconds: 57),
              speedHistory: List.generate(
                70,
                (i) => SpeedPoint(
                  downloadSpeed: 700000 + (i * i * 2191) % 1200000,
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        expect(tester.takeException(), isNull);
        expect(find.byType(Scrollable), findsNothing);
        final log = find.byTooltip('Журнал подключения');
        final graph = find.byType(LiveSparkline);
        final version = find.text('v1.6.19-phone');
        expect(log.hitTestable(), findsOneWidget);
        expect(
          find.byTooltip('Переподключить и применить настройки').hitTestable(),
          findsOneWidget,
        );
        expect(
          find.bySemanticsLabel('отключить').hitTestable(),
          findsOneWidget,
        );
        final graphRect = tester.getRect(graph);
        expect(graphRect.height, greaterThanOrEqualTo(20));
        expect(graphRect.bottom, lessThanOrEqualTo(size.height));
        expect(graphRect.right, lessThanOrEqualTo(size.width));
        expect(tester.getTopLeft(version).dy, greaterThanOrEqualTo(0));
        expect(
          tester.getTopRight(version).dx,
          lessThanOrEqualTo(tester.getTopLeft(log).dx),
        );
        expect(tester.getBottomLeft(log).dy, lessThan(graphRect.top));
        await tester.drag(graph, const Offset(0, -140));
        await tester.pump();
        expect(tester.getRect(graph), graphRect);
        expect(log.hitTestable(), findsOneWidget);
        await capture(tester, 'home-live-${size.width.toInt()}-$scale');
      });
    }
  }

  testWidgets('a failed lookup can be retried without changing VPN state', (
    tester,
  ) async {
    var calls = 0;
    await pumpScreen(
      tester,
      selected: longConfig,
      vpn: const VpnState2(connectionState: VpnState.connected),
      lookup: () async {
        if (++calls == 1) throw const SocketException('test timeout');
        return const IpInfo(ip: '192.0.2.17', countryCode: 'nl', country: 'NL');
      },
    );
    await tester.pump();
    expect(find.text('ONLINE'), findsOneWidget);
    expect(find.textContaining('IP недоступен'), findsNothing);
    await tester.tap(find.text('Проверить IP'));
    await tester.pump();
    await tester.pump();
    await tester.pump();
    expect(find.text('NL · 192.0.2.17'), findsOneWidget);
    expect(find.text('ONLINE'), findsOneWidget);
    expect(calls, 2);
  });

  testWidgets(
    'disabled lookup does not contact the IP service or offer retry',
    (tester) async {
      var calls = 0;
      await pumpScreen(
        tester,
        vpn: const VpnState2(connectionState: VpnState.connected),
        enabled: false,
        lookup: () async {
          calls++;
          return null;
        },
      );
      await tester.pump();
      expect(calls, 0);
      expect(find.text('Проверить IP'), findsNothing);
      expect(find.text('— · —'), findsNothing);
      expect(find.text('ONLINE'), findsOneWidget);
    },
  );

  testWidgets('VPN can be stopped even after the selected server was removed', (
    tester,
  ) async {
    await pumpScreen(
      tester,
      vpn: const VpnState2(connectionState: VpnState.connected),
    );
    await tester.tap(find.bySemanticsLabel('отключить'));
    await tester.pump();
    expect(find.text('OFFLINE'), findsOneWidget);
  });

  testWidgets(
    'version, journal and graph fit between the system bars and tabs',
    (tester) async {
      setPhoneSize(tester, width: 384, height: 832);
      tester.view.padding = const FakeViewPadding(top: 28, bottom: 20);
      addTearDown(tester.view.resetPadding);
      final messenger = tester.binding.defaultBinaryMessenger;
      for (final channel in [
        const MethodChannel(AppConstants.methodChannel),
        const MethodChannel('${AppConstants.methodChannel}/events'),
      ]) {
        messenger.setMockMethodCallHandler(channel, (_) async => null);
        addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      }
      final server = VpnConfig(
        id: 'fixture',
        name: 'Амстердам',
        protocol: VpnProtocol.vless,
        address: 'nl.example.test',
        port: 443,
        uuid: 'fixture',
        security: VpnSecurity.tls,
        transport: VpnTransport.tcp,
        createdAt: DateTime(2026),
        probeStatus: ProbeStatus.success,
        lastPingedAt: DateTime.now(),
        latencyMs: 46,
      );
      await tester.pumpWidget(
        withOverrides(
          const RepaintBoundary(key: Key('capture'), child: TeapodApp()),
          selected: server,
          lookup: () async =>
              const IpInfo(ip: '192.0.2.17', country: 'NL', countryCode: 'NL'),
          vpn: VpnState2(
            connectionState: VpnState.connected,
            appliedMode: 'all',
            appliedServerIdentity: server.connectionIdentity,
            stats: VpnStats(
              downloadSpeedBps: 2330000,
              uploadSpeedBps: 82000,
              uploadBytes: 12300435,
              downloadBytes: 894907123,
              connectedDuration: const Duration(minutes: 28, seconds: 45),
              speedHistory: [
                for (final v in [
                  1,
                  4,
                  3,
                  2,
                  4,
                  3,
                  6,
                  8,
                  5,
                  2,
                  4,
                  5,
                  8,
                  12,
                  11,
                  16,
                  10,
                  6,
                  3,
                  4,
                  2,
                  3,
                  2,
                  6,
                  8,
                  7,
                  9,
                  14,
                  16,
                  10,
                  7,
                  8,
                  4,
                  2,
                  5,
                  7,
                  6,
                  10,
                  15,
                  17,
                  12,
                  14,
                  18,
                ])
                  SpeedPoint(downloadSpeed: v * 125000),
              ],
            ),
          ),
        ),
      );
      await tester.runAsync(
        () => precacheImage(
          const AssetImage('assets/brave_opossum.png'),
          tester.element(find.byType(HomeScreen)),
        ),
      );
      await tester.pumpAndSettle();
      final log = find.byTooltip('Журнал подключения');
      expect(
        tester.getTopLeft(find.text('v1.6.19-phone')).dy,
        greaterThanOrEqualTo(28),
      );
      expect(
        tester.getBottomLeft(find.byType(LiveSparkline)).dy,
        lessThan(tester.getTopLeft(find.text('НАСТРОЙКИ')).dy),
      );
      expect(log.hitTestable(), findsOneWidget);
      await capture(tester, 'home-online-phone');
      await tester.tap(log);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byTooltip('Экспорт журнала').hitTestable(), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('the empty server row opens configuration import', (
    tester,
  ) async {
    await pumpScreen(tester);
    await tester.tap(find.text('Добавить конфигурацию'));
    final container = ProviderScope.containerOf(
      tester.element(find.byType(HomeScreen)),
    );
    expect(container.read(tabIndexProvider), 1);
  });

  for (final width in [320.0, 360.0]) {
    for (final scale in [1.0, 1.5, 2.0]) {
      for (final brightness in Brightness.values) {
        for (final state in VpnState.values) {
          testWidgets('$state at ${width}px scale $scale ${brightness.name}', (
            tester,
          ) async {
            await pumpScreen(
              tester,
              width: width,
              scale: scale,
              brightness: brightness,
              selected: longConfig,
              vpn: VpnState2(
                connectionState: state,
                appliedMode: 'proxyOnly',
                appliedSource: 'managed',
                error: state == VpnState.error
                    ? 'Длинное сообщение об ошибке: проверьте выбранную конфигурацию и сетевое подключение.'
                    : null,
              ),
            );
            if (width == 320 &&
                scale == 2 &&
                brightness == Brightness.dark &&
                [
                  VpnState.awaitingPermission,
                  VpnState.stopBlocked,
                ].contains(state)) {
              await capture(tester, 'home-${state.name}-320-large');
            }
          });
        }
      }
    }
  }

  testWidgets('consent cancellation has an executable semantic tap action', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await pumpScreen(
      tester,
      vpn: const VpnState2(connectionState: VpnState.awaitingPermission),
    );
    final cancel = tester.getSemantics(
      find.bySemanticsLabel('отменить подключение'),
    );
    expect(cancel.getSemanticsData().hasAction(ui.SemanticsAction.tap), isTrue);
    cancel.owner!.performAction(cancel.id, ui.SemanticsAction.tap);
    await tester.pump();
    expect(find.text('OFFLINE'), findsOneWidget);
    semantics.dispose();
  });

  for (final brightness in Brightness.values) {
    testWidgets(
      'network settings scroll to last field at 320px with keyboard ${brightness.name}',
      (tester) async {
        await pumpScreen(
          tester,
          width: 320,
          scale: 2,
          brightness: brightness,
          keyboard: 340,
          screen: const NetworkSettingsScreen(),
        );
        await tester.scrollUntilVisible(
          find.text('Observatory мин. интервал, сек'),
          220,
          scrollable: find.byType(Scrollable).first,
          maxScrolls: 60,
        );
        await tester.pumpAndSettle();
        await capture(tester, 'network-keyboard-${brightness.name}');
      },
    );
    testWidgets(
      'long configuration row fits 320px at scale 2 ${brightness.name}',
      (tester) async {
        await pumpScreen(
          tester,
          width: 320,
          scale: 2,
          brightness: brightness,
          selected: longConfig,
          screen: const ConfigsScreen(),
        );
      },
    );
  }

  testWidgets('SOCKS-only mode marks TUN counters unavailable, not zero', (
    tester,
  ) async {
    await pumpScreen(
      tester,
      selected: longConfig,
      vpn: const VpnState2(
        connectionState: VpnState.connected,
        appliedMode: 'proxyOnly',
      ),
    );
    expect(find.text('00:00:00'), findsNothing);
    expect(find.text('bit/s'), findsNothing);
    expect(find.text('пик —'), findsOneWidget);
    expect(find.text('↓ —'), findsOneWidget);
  });

  testWidgets('empty home leads to configuration import', (tester) async {
    await pumpScreen(tester);
    await tester.tap(find.bySemanticsLabel('добавить конфигурацию'));
    final container = ProviderScope.containerOf(
      tester.element(find.byType(HomeScreen)),
    );
    expect(container.read(tabIndexProvider), 1);
  });

  testWidgets('connection errors are visible with a route to the log', (
    tester,
  ) async {
    await pumpScreen(
      tester,
      vpn: const VpnState2(
        connectionState: VpnState.error,
        error: 'Connection timeout',
      ),
    );
    expect(find.text('ОШИБКА'), findsOneWidget);
    expect(find.byTooltip('Журнал подключения'), findsOneWidget);
    await capture(tester, 'home-connection-error');
  });

  testWidgets('import remains usable with a keyboard and large text', (
    tester,
  ) async {
    await pumpScreen(
      tester,
      scale: 1.5,
      keyboard: 340,
      screen: const AddConfigScreen(),
    );
    expect(tester.takeException(), isNull);
    await tester.scrollUntilVisible(
      find.text('ДОБАВИТЬ'),
      150,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await capture(tester, 'import-keyboard-large');
  });

  for (final entry in {
    'configs': const ConfigsScreen(),
    'routing': const RoutingScreen(),
    'settings': const SettingsScreen(),
  }.entries) {
    for (final scale in [1.0, 1.5, 2.0]) {
      testWidgets('${entry.key} fits at text scale $scale', (tester) async {
        await pumpScreen(tester, screen: entry.value, scale: scale);
        expect(tester.takeException(), isNull);
        await capture(tester, '${entry.key}-$scale');
      });
    }
  }

  test('the large preference never reduces the system text size', () {
    expect(
      const AppTextScaler(TextScaler.linear(1.8), minimum: 1.2).scale(20),
      36,
    );
    expect(
      const AppTextScaler(TextScaler.noScaling, minimum: 1.2).scale(20),
      24,
    );
  });
}
