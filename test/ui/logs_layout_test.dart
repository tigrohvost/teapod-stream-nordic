import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:teapodstream/core/constants/app_constants.dart';
import 'package:teapodstream/core/models/vpn_log_entry.dart';
import 'package:teapodstream/core/services/log_service.dart';
import 'package:teapodstream/protocols/xray/xray_engine.dart';
import 'package:teapodstream/providers/vpn_provider.dart';
import 'package:teapodstream/ui/screens/logs_screen.dart';
import 'package:teapodstream/ui/theme/app_colors.dart';
import 'package:teapodstream/ui/theme/app_theme.dart';

class _Vpn extends VpnNotifier {
  int clears = 0;
  bool failClear = false;

  @override
  VpnState2 build() => const VpnState2();

  @override
  Future<void> clearNativeLogs() async {
    clears++;
    if (failClear) throw PlatformException(code: 'IO', message: '/private/log');
  }

  @override
  Future<String?> getLogFilePath() async =>
      throw PlatformException(code: 'IO', message: '/private/log');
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

  const channel = MethodChannel(AppConstants.methodChannel);
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  test(
    'native journal errors use stable codes without private details',
    () async {
      messenger.setMockMethodCallHandler(channel, (_) async {
        throw PlatformException(
          code: 'IO',
          message: '/private/log',
          details: 'secret',
        );
      });
      Matcher failure(String code) => isA<PlatformException>()
          .having((e) => e.code, 'code', code)
          .having((e) => e.details, 'details', isNull)
          .having((e) => e.message, 'message', isNot(contains('/private')));
      final engine = XrayEngine();
      await expectLater(engine.getLogs(), throwsA(failure('LOG_READ_FAILED')));
      await expectLater(
        engine.clearLogs(),
        throwsA(failure('LOG_CLEAR_FAILED')),
      );
    },
  );

  test('a damaged line does not hide other journal entries', () async {
    messenger.setMockMethodCallHandler(
      channel,
      (_) async => [
        '1|info|first',
        '8640000000000001|warning|bad time',
        'unparseable',
        '2|info|last',
      ],
    );
    expect((await XrayEngine().getLogs()).map((e) => e.message), [
      'first',
      'last',
    ]);
  });

  testWidgets('failed clear keeps the buffer and permits a retry', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 480);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final vpn = _Vpn()..failClear = true;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [vpnProvider.overrideWith(() => vpn)],
        child: MaterialApp(
          theme: AppTheme.build(Brightness.light, AppColors.accentCyan),
          home: const LogsScreen(),
        ),
      ),
    );
    final container = ProviderScope.containerOf(
      tester.element(find.byType(LogsScreen)),
    );
    container.read(logServiceProvider.notifier).loadFromEntries([
      VpnLogEntry.info('Запуск'),
    ]);
    await tester.pump();
    Future<void> confirmClear() async {
      await tester.tap(find.byTooltip('Очистить журнал'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Очистить'));
      await tester.pumpAndSettle();
    }

    await confirmClear();
    expect(
      find.textContaining('Не удалось полностью очистить'),
      findsOneWidget,
    );
    expect(find.textContaining('/private'), findsNothing);
    expect(container.read(logServiceProvider).single.message, 'Запуск');
    vpn.failClear = false;
    await confirmClear();
    expect(vpn.clears, 2);
    expect(container.read(logServiceProvider), isEmpty);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Экспорт журнала'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Не удалось экспортировать'), findsOneWidget);
    expect(find.textContaining('/private'), findsNothing);
  });

  for (final size in [
    const Size(320, 568),
    const Size(640, 320),
    const Size(390, 800),
  ]) {
    for (final scale in [1.0, 2.0]) {
      testWidgets('journal from home at $size × $scale', (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = size;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final vpn = _Vpn();
        await tester.pumpWidget(
          ProviderScope(
            overrides: [vpnProvider.overrideWith(() => vpn)],
            child: MaterialApp(
              theme: AppTheme.build(Brightness.light, AppColors.accentCyan),
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context).copyWith(
                  textScaler: TextScaler.linear(scale),
                  padding: const EdgeInsets.only(top: 24, bottom: 24),
                ),
                child: child!,
              ),
              home: const LogsScreen(breadcrumbParent: 'home'),
            ),
          ),
        );
        final container = ProviderScope.containerOf(
          tester.element(find.byType(LogsScreen)),
        );
        container.read(logServiceProvider.notifier).loadFromEntries([
          VpnLogEntry.info('Запуск'),
          VpnLogEntry.error(
            'Длинное сообщение об ошибке для проверки переноса строк',
          ),
        ]);
        await tester.pump();
        expect(tester.takeException(), isNull);
        expect(find.byType(ListView), findsOneWidget);
        expect(tester.getSize(find.byType(ListView)).height, greaterThan(48));
        for (final tooltip in [
          'Диагностика туннеля',
          'Экспорт журнала',
          'Очистить журнал',
        ]) {
          final button = find.byTooltip(tooltip);
          expect(button.hitTestable(), findsOneWidget);
          final target = tester.getSize(button);
          expect(target.width, greaterThanOrEqualTo(48));
          expect(target.height, greaterThanOrEqualTo(48));
        }

        // The live indicator animates continuously on taller screens.
        Future<void> pumpTransition() async {
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 350));
          await tester.pump();
          expect(tester.takeException(), isNull);
        }

        await tester.tap(find.byTooltip('Очистить журнал'));
        await pumpTransition();
        expect(find.text('Очистить журнал?'), findsOneWidget);
        await tester.tap(find.text('Отмена'));
        await pumpTransition();
        expect(vpn.clears, 0);
        expect(container.read(logServiceProvider), hasLength(2));

        await tester.tap(find.byTooltip('Очистить журнал'));
        await pumpTransition();
        await tester.tap(find.text('Очистить'));
        await pumpTransition();
        expect(vpn.clears, 1);
        expect(container.read(logServiceProvider), isEmpty);
      });
    }
  }
}
