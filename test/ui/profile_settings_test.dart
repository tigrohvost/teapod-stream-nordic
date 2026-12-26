import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:teapodstream/core/models/app_info.dart';
import 'package:teapodstream/core/models/dns_config.dart';
import 'package:teapodstream/core/models/profile.dart';
import 'package:teapodstream/core/models/routing_settings.dart';
import 'package:teapodstream/core/services/profile_storage_service.dart';
import 'package:teapodstream/core/services/settings_service.dart';
import 'package:teapodstream/providers/app_icon_provider.dart';
import 'package:teapodstream/providers/apps_provider.dart';
import 'package:teapodstream/providers/config_provider.dart';
import 'package:teapodstream/providers/geo_provider.dart';
import 'package:teapodstream/providers/profile_provider.dart';
import 'package:teapodstream/providers/settings_provider.dart';
import 'package:teapodstream/providers/vpn_provider.dart';
import 'package:teapodstream/ui/screens/dns_settings_screen.dart';
import 'package:teapodstream/ui/screens/network_settings_screen.dart';
import 'package:teapodstream/ui/screens/routing_screen.dart';
import 'package:teapodstream/ui/screens/split_tunnel_screen.dart';
import 'package:teapodstream/ui/theme/app_colors.dart';
import 'package:teapodstream/ui/theme/app_theme.dart';
import 'package:teapodstream/ui/widgets/settings_shared.dart';

class _Vpn extends VpnNotifier {
  @override
  VpnState2 build() => const VpnState2();
}

class _Geo extends GeoNotifier {
  @override
  GeoState build() => GeoReady();
}

const _initial = AppSettings(
  randomPort: false,
  socksPort: 10808,
  mtu: 1500,
  obsProbeIntervalSec: 600,
  includedPackages: {'example.one'},
  routing: RoutingSettings(
    direction: RoutingDirection.bypass,
    domainEnabled: true,
    domainZones: ['test'],
  ),
);

Future<ProviderContainer> _open(
  WidgetTester tester,
  Widget child, {
  bool locked = false,
  bool emptyApps = false,
}) async {
  FlutterSecureStorage.setMockInitialValues({});
  SharedPreferences.setMockInitialValues({});
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(360, 800);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await ProfileStorageService().commit(
    (old) => (
      profiles: [
        Profile(
          id: 'a',
          name: 'A',
          readonly: locked,
          settings: _initial,
          createdAt: DateTime(2026),
        ),
        Profile(
          id: 'b',
          name: 'B',
          settings: _initial.copyWith(socksPort: 12345),
          createdAt: DateTime(2026),
        ),
      ],
      activeProfileId: 'a',
      revision: old.revision,
    ),
  );
  final container = ProviderContainer(
    overrides: [
      vpnProvider.overrideWith(_Vpn.new),
      geoProvider.overrideWith(_Geo.new),
      effectiveConfigProvider.overrideWith((ref) => null),
      pendingReconnectProvider.overrideWith((ref) => false),
      installedAppsProvider.overrideWith(
        (ref) async => emptyApps
            ? const <AppInfo>[]
            : const [
                AppInfo(packageName: 'example.one', appName: 'Первое'),
                AppInfo(packageName: 'example.two', appName: 'Второе'),
              ],
      ),
      appIconProvider('example.one').overrideWith((ref) async => null),
      appIconProvider('example.two').overrideWith((ref) async => null),
    ],
  );
  addTearDown(container.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: AppTheme.build(Brightness.dark, AppColors.accentCyan),
        home: child,
      ),
    ),
  );
  await tester.pumpAndSettle();
  return container;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    GoogleFonts.config.allowRuntimeFetching = false;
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
  });

  testWidgets('DNS readonly mode has no save action or mutable controls', (
    tester,
  ) async {
    final container = await _open(
      tester,
      const DnsSettingsScreen(),
      locked: true,
    );
    expect(find.byType(ReadonlyProfileNotice), findsOneWidget);
    expect(find.text('Сохранить'), findsNothing);
    await tester.tap(find.text('Напрямую'));
    await tester.pump();
    expect(find.text('Профиль только для чтения'), findsOneWidget);
    expect(
      container.read(settingsProvider).requireValue.dnsMode,
      DnsMode.proxy,
    );
    expect(
      await container
          .read(settingsProvider.notifier)
          .save(
            _initial.copyWith(dnsMode: DnsMode.direct),
            expectedProfileId: 'a',
          ),
      isFalse,
    );
    expect((await ProfileStorageService().load()).revision, 1);
  });

  testWidgets('DNS draft and old callbacks cannot cross a profile switch', (
    tester,
  ) async {
    final container = await _open(tester, const DnsSettingsScreen());
    await tester.tap(find.text('Напрямую'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<SetSegSquare>(find.byType(SetSegSquare).first).value,
      'direct',
    );
    await container.read(profileProvider.notifier).switchProfile('b');
    await tester.pumpAndSettle();
    expect(
      tester.widget<SetSegSquare>(find.byType(SetSegSquare).first).value,
      'proxy',
    );
    expect(
      await container
          .read(settingsProvider.notifier)
          .save(_initial.copyWith(mtu: 1300), expectedProfileId: 'a'),
      isFalse,
    );
    expect(container.read(settingsProvider).requireValue.socksPort, 12345);
    expect((await ProfileStorageService().loadActiveSettings())!.mtu, 1500);
  });

  testWidgets(
    'routing readonly mode keeps the active rules visible and immutable',
    (tester) async {
      final container = await _open(
        tester,
        const RoutingScreen(),
        locked: true,
      );
      expect(find.byType(ReadonlyProfileNotice), findsOneWidget);
      await tester.tap(find.text('FULL'));
      await tester.pumpAndSettle();
      expect(
        container.read(settingsProvider).requireValue.routing.direction,
        RoutingDirection.bypass,
      );
      await tester.scrollUntilVisible(
        find.text('.test'),
        160,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('+ суффикс'), findsNothing);
      await tester.tap(find.text('.test'));
      await tester.pump();
      expect((await ProfileStorageService().load()).revision, 1);
    },
  );

  testWidgets(
    'readonly split tunnel still permits search but never changes apps',
    (tester) async {
      final container = await _open(
        tester,
        const SplitTunnelScreen(),
        locked: true,
      );
      expect(find.byType(ReadonlyProfileNotice), findsOneWidget);
      await tester.tap(find.text('КРОМЕ'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'торое');
      await tester.pumpAndSettle();
      expect(find.text('Первое'), findsNothing);
      await tester.ensureVisible(find.text('Второе'));
      await tester.tap(find.text('Второе'));
      await tester.pumpAndSettle();
      expect(container.read(settingsProvider).requireValue.includedPackages, {
        'example.one',
      });
      expect((await ProfileStorageService().load()).revision, 1);
    },
  );

  testWidgets('empty Android result does not erase split tunnel choices', (
    tester,
  ) async {
    final container = await _open(
      tester,
      const SplitTunnelScreen(),
      emptyApps: true,
    );
    expect(find.text('Список приложений недоступен'), findsOneWidget);
    expect(container.read(settingsProvider).requireValue.includedPackages, {
      'example.one',
    });
    expect((await ProfileStorageService().load()).revision, 1);
  });

  for (final (field, invalid, valid, previous) in [
    ('socksPort', '80', '10809', '10808'),
    ('mtu', '500', '1400', '1500'),
    ('obsProbeIntervalSec', '99999', '0', '600'),
  ]) {
    testWidgets('$field saves once on completion and rejects invalid values', (
      tester,
    ) async {
      final container = await _open(tester, const NetworkSettingsScreen());
      final box = find.byKey(ValueKey(field));
      final input = find.descendant(of: box, matching: find.byType(TextField));
      await tester.scrollUntilVisible(
        box,
        180,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.enterText(input, invalid);
      await tester.pump();
      expect((await ProfileStorageService().load()).revision, 1);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(find.textContaining('Не сохранено'), findsOneWidget);
      expect(tester.widget<TextField>(input).controller!.text, previous);
      expect((await ProfileStorageService().load()).revision, 1);
      await tester.enterText(input, valid);
      await tester.pump();
      expect((await ProfileStorageService().load()).revision, 1);
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
      expect(
        container.read(settingsProvider).requireValue.toJson()[field],
        int.parse(valid),
      );
      final stored = await ProfileStorageService().load();
      expect(stored.revision, 2);
      expect(stored.profiles.first.settings.toJson()[field], int.parse(valid));
      expect(stored.profiles.last.settings.socksPort, 12345);
    });
  }
}
