import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:teapodstream/core/services/config_storage_service.dart';
import 'package:teapodstream/providers/config_provider.dart';
import 'package:teapodstream/providers/vpn_provider.dart';
import 'package:teapodstream/ui/screens/configs_screen.dart';
import 'package:teapodstream/ui/theme/app_colors.dart';
import 'package:teapodstream/ui/theme/app_theme.dart';

class _Vpn extends VpnNotifier {
  @override
  VpnState2 build() => const VpnState2();
}

class _Catalog extends ConfigNotifier {
  final calls = <List<String>>[];
  final entries = [
    for (final id in ['a', 'b'])
      Subscription(
        id: id,
        name: 'Group $id',
        url: 'https://example.test/$id?token=private-token',
        createdAt: DateTime(2026),
      ),
  ];

  @override
  Future<ConfigState> build() async => ConfigState(subscriptions: entries);

  @override
  Future<SubscriptionRefreshResult> refreshSubscription(
    Subscription original, {
    bool allowSelfSigned = false,
  }) async {
    calls.add([original.id]);
    if (calls.length == 1) throw FormatException(original.url);
    return const SubscriptionRefreshResult.superseded();
  }

  @override
  Future<SubscriptionRefreshSummary> refreshSubscriptions({
    List<Subscription>? only,
  }) async {
    calls.add((only ?? entries).map((s) => s.id).toList());
    return SubscriptionRefreshSummary(
      updated: 1,
      superseded: 0,
      skippedConfigs: 0,
      failed: only == null ? [entries.last] : const [],
    );
  }
}

Future<_Catalog> _open(WidgetTester tester, {DateTime? expiry}) async {
  final catalog = _Catalog();
  if (expiry != null) {
    catalog.entries[0] = catalog.entries[0].copyWith(expireAt: expiry);
  }
  SharedPreferences.setMockInitialValues({});
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        configProvider.overrideWith(() => catalog),
        vpnProvider.overrideWith(_Vpn.new),
      ],
      child: MaterialApp(
        theme: AppTheme.build(Brightness.dark, AppColors.accentCyan),
        home: const ConfigsScreen(),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return catalog;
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

  testWidgets(
    'a subscription that expired a moment ago offers a data refresh, not renewal',
    (tester) async {
      tester.view.physicalSize = const Size(320, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final catalog = await _open(
        tester,
        expiry: DateTime.now().subtract(const Duration(seconds: 2)),
      );
      expect(find.text('Срок истёк'), findsOneWidget);
      await tester.tap(find.text('Group a'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.textContaining('Срок истёк '), findsOneWidget);
      expect(find.text('RENEW'), findsNothing);
      await tester.tap(find.text('Обновить данные'));
      await tester.pumpAndSettle();
      expect(catalog.calls, [
        ['a'],
      ]);
    },
  );

  testWidgets(
    'tomorrow at local midnight is not today even when less than a day away',
    (tester) async {
      final midnight = DateUtils.addDaysToDate(DateTime.now(), 1);
      await _open(tester, expiry: midnight.toUtc());
      expect(find.text('Истекает завтра'), findsOneWidget);
      expect(find.text('Истекает сегодня'), findsNothing);
      await tester.tap(find.text('Group a'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Действует до '), findsOneWidget);
      expect(find.textContaining('00:00'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    },
  );

  testWidgets('batch shows totals and retries only the failures', (
    tester,
  ) async {
    final catalog = await _open(tester);
    await tester.tap(find.byIcon(Icons.refresh_rounded).first);
    await tester.pumpAndSettle();
    expect(find.textContaining('Обновлено подписок — 1 из 2'), findsOneWidget);
    expect(find.textContaining('private-token'), findsNothing);
    await tester.tap(find.text('Повторить (1)'));
    await tester.pumpAndSettle();
    expect(catalog.calls, [
      ['a', 'b'],
      ['b'],
    ]);
    expect(find.text('Обновлено подписок — 1 из 1'), findsOneWidget);
    expect(find.text('Повторить (1)'), findsNothing);
  });

  testWidgets('single retry does not claim success for a stale snapshot', (
    tester,
  ) async {
    final catalog = await _open(tester);
    await tester.tap(find.byTooltip('Обновить подписку').first);
    await tester.pumpAndSettle();
    expect(find.textContaining('private-token'), findsNothing);
    await tester.tap(find.text('Повторить'));
    await tester.pumpAndSettle();
    expect(catalog.calls, [
      ['a'],
      ['a'],
    ]);
    expect(find.textContaining('Запрос устарел'), findsOneWidget);
    expect(find.text('Подписка обновлена'), findsNothing);
  });
}
