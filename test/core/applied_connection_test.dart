import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:teapodstream/core/constants/app_constants.dart';
import 'package:teapodstream/core/interfaces/vpn_engine.dart';
import 'package:teapodstream/core/models/connection_fingerprint.dart';
import 'package:teapodstream/core/models/vpn_config.dart';
import 'package:teapodstream/core/models/vpn_log_entry.dart';
import 'package:teapodstream/core/services/log_service.dart';
import 'package:teapodstream/core/services/settings_service.dart';
import 'package:teapodstream/protocols/xray/vless_parser.dart';
import 'package:teapodstream/protocols/xray/xray_engine.dart';
import 'package:teapodstream/providers/config_provider.dart';
import 'package:teapodstream/providers/settings_provider.dart';
import 'package:teapodstream/providers/vpn_provider.dart';

final a = VlessParser.parseUri('trojan://secret-a@a.example.test:443#Oslo')!;
final b = VlessParser.parseUri('trojan://secret-b@b.example.test:443#Riga')!;

class _Settings extends SettingsNotifier {
  @override
  Future<AppSettings> build() async => const AppSettings();
}

class _Configs extends ConfigNotifier {
  @override
  Future<ConfigState> build() async =>
      ConfigState(configs: [a, b], activeConfigId: b.id);
  void select(VpnConfig config) {
    state = AsyncData(state.requireValue.copyWith(activeConfigId: config.id));
  }
}

class _Engine extends XrayEngine {
  int stops = 0;
  int attempts = 0;
  bool confirmStop = false;
  final starts = <VpnConfig>[];
  final validation = Completer<void>();
  final logs = Completer<List<VpnLogEntry>>();
  final events = StreamController<dynamic>(sync: true);

  @override
  Future<List<VpnLogEntry>> getLogs() => logs.future;
  @override
  Future<void> clearLogs() async {}
  @override
  Future<List<Map<String, int>>> getStatsHistory() async => [];
  @override
  Future<NativeVpnState?> queryVpnState() async => (
    state: stops == 0 ? VpnState.connected : VpnState.disconnected,
    rawState: stops == 0 ? 'connected' : 'disconnected',
    socksPort: 10808,
    socksUser: '',
    socksPassword: '',
    connectedAtMs: 123,
    sessionId: 5,
    mode: 'all',
    plan: <String, dynamic>{
      'serverIdentity': a.connectionIdentity,
      'fingerprint': connectionFingerprint(const AppSettings()),
    },
  );

  @override
  Future<void> validate(VpnConfig config, VpnEngineOptions options) {
    attempts++;
    return validation.future;
  }

  @override
  Future<void> disconnect() async {
    stops++;
    events.add({
      'type': 'state',
      'value': confirmStop ? 'disconnected' : 'stopBlocked',
      'sessionId': 5,
    });
  }

  @override
  Future<void> connect(
    VpnConfig config,
    VpnEngineOptions options, {
    int revision = 0,
    String? fingerprint,
  }) async {
    starts.add(config);
    events.add({
      'type': 'state',
      'value': 'connected',
      'sessionId': 6,
      'socksPort': options.socksPort,
      'connectedAtMs': 456,
      'planInfo': jsonEncode({
        'serverIdentity': config.connectionIdentity,
        'fingerprint': fingerprint,
      }),
    });
  }
}

Future<(ProviderContainer, _Engine, _Configs)> _start() async {
  final engine = _Engine();
  final configs = _Configs();
  final c = ProviderContainer(
    overrides: [
      vpnEngineProvider.overrideWithValue(engine),
      vpnEventProvider.overrideWithValue(engine.events.stream),
      settingsProvider.overrideWith(_Settings.new),
      configProvider.overrideWith(() => configs),
    ],
  );
  addTearDown(() async {
    c.dispose();
    await engine.events.close();
  });
  c.read(vpnProvider);
  await c.read(configProvider.future);
  await Future<void>.delayed(Duration.zero);
  return (c, engine, configs);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  for (final changed in [false, true]) {
    test(
      'confirmed stop applies only the validated server, changed=$changed',
      () async {
        final (c, engine, configs) = await _start();
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        const permission = MethodChannel(
          'flutter.baseflow.com/permissions/methods',
        );
        messenger.setMockMethodCallHandler(permission, (call) async {
          if (changed) configs.select(a);
          return {for (final id in call.arguments as List) id: 1};
        });
        addTearDown(() => messenger.setMockMethodCallHandler(permission, null));
        engine.confirmStop = true;
        engine.validation.complete();
        await c.read(vpnProvider.notifier).reconnectWithNewConfig();
        expect(engine.stops, 1);
        if (changed) {
          expect(engine.starts, isEmpty);
          expect(c.read(vpnProvider).error, contains('Выбор изменился'));
        } else {
          expect(engine.starts, [b]);
          expect(c.read(appliedServerProvider), b);
          expect(c.read(pendingReconnectProvider), isFalse);
        }
      },
    );
  }

  test(
    'plan reports only a local identity, no display name or raw secrets',
    () async {
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      const channel = MethodChannel(AppConstants.methodChannel);
      late String plan;
      messenger.setMockMethodCallHandler(channel, (call) async {
        plan = (call.arguments as Map)['planInfo'] as String;
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      await XrayEngine().connect(
        a,
        const VpnEngineOptions(
          socksPort: 10808,
          httpPort: 0,
          socksUser: '',
          socksPassword: 'test-socks-pass',
        ),
      );
      expect(jsonDecode(plan)['serverIdentity'], a.connectionIdentity);
      for (final value in [a.address, a.name, 'secret-a', 'test-socks-pass']) {
        expect(plan, isNot(contains(value)));
      }
    },
  );

  test(
    'startup adopts the running server even while log history is pending',
    () async {
      final (c, engine, _) = await _start();
      expect(c.read(effectiveConfigProvider)?.name, b.name);
      expect(c.read(appliedServerProvider)?.name, a.name);
      expect(c.read(pendingReconnectProvider), isFalse);
      engine.logs.completeError(StateError('PRIVATE'));
      await Future<void>.delayed(const Duration(milliseconds: 250));
      final warning = c.read(logServiceProvider).single;
      expect(warning.message, contains('журнал'));
      expect(warning.message, isNot(contains('PRIVATE')));
      expect(c.read(vpnProvider).isConnected, isTrue);
      expect(engine.stops, 0);
    },
  );

  test(
    'a malformed legacy plan never hides or misattributes a live session',
    () async {
      final (c, engine, _) = await _start();
      for (final bad in ['{', '[]', '{"serverIdentity":99,"revision":false}']) {
        engine.events.add({
          'type': 'state',
          'sessionId': 9,
          'value': 'connected',
          'socksPort': 10808,
          'planInfo': bad,
        });
        expect(c.read(vpnProvider).isConnected, isTrue);
        expect(c.read(appliedServerProvider), isNull);
      }
    },
  );

  test('old log history cannot reappear after clearing', () async {
    final (c, engine, _) = await _start();
    await c.read(vpnProvider.notifier).clearNativeLogs();
    engine.logs.complete([VpnLogEntry.info('old')]);
    await Future<void>.delayed(Duration.zero);
    expect(c.read(logServiceProvider), isEmpty);
  });

  test(
    'a rejected selection preserves the session, selecting it again is a no-op',
    () async {
      final (c, engine, configs) = await _start();
      final notifier = c.read(vpnProvider.notifier);
      final change = notifier.reconnectWithNewConfig();
      await Future<void>.delayed(Duration.zero);
      engine.validation.completeError(StateError('PRIVATE'));
      await change;
      expect(c.read(vpnProvider).error, contains('сохранено'));
      expect(c.read(appliedServerProvider), a);
      expect(c.read(effectiveConfigProvider), b);
      expect(c.read(vpnProvider).isConnected, isTrue);
      configs.select(a);
      await notifier.reconnectWithNewConfig(
        expectedIdentity: a.connectionIdentity,
      );
      expect(engine.attempts, 1);
      expect(engine.stops, 0);
      expect(c.read(vpnProvider).error, isNull);
    },
  );

  test(
    'AUTO can change during validation without interrupting the old connection',
    () async {
      final (c, engine, configs) = await _start();
      final change = c.read(vpnProvider.notifier).reconnectWithNewConfig();
      await Future<void>.delayed(Duration.zero);
      expect(engine.attempts, 1);
      configs.select(a);
      engine.validation.complete();
      await change;
      expect(engine.stops, 0);
      expect(c.read(vpnProvider).isConnected, isTrue);
    },
  );

  test('stopBlocked prevents a second connection after validation', () async {
    final (c, engine, _) = await _start();
    engine.validation.complete();
    await c.read(vpnProvider.notifier).reconnectWithNewConfig();
    expect(engine.stops, 1);
    expect(c.read(vpnProvider).connectionState, VpnState.stopBlocked);
    await c.read(vpnProvider.notifier).reconnectWithNewConfig();
    expect(engine.attempts, 1);
  });

  test(
    'new native plan, legacy plan and disconnect clear stale metadata',
    () async {
      final (c, engine, _) = await _start();
      void event(int id, String plan) => engine.events.add({
        'type': 'state',
        'value': 'connected',
        'sessionId': id,
        'socksPort': 10808,
        'connectedAtMs': id * 1000,
        'planInfo': plan,
      });
      event(6, jsonEncode({'serverIdentity': b.connectionIdentity}));
      expect(c.read(appliedServerProvider), b);
      expect(c.read(vpnProvider).appliedFingerprint, isNull);
      event(7, '{}');
      expect(c.read(appliedServerProvider), isNull);
      expect(c.read(vpnProvider).appliedServerIdentity, isNull);
      event(6, jsonEncode({'serverIdentity': b.connectionIdentity}));
      expect(c.read(appliedServerProvider), isNull);
      engine.events.add({
        'type': 'state',
        'value': 'disconnected',
        'sessionId': 7,
      });
      expect(c.read(vpnProvider).connectionState, VpnState.disconnected);
    },
  );
}
