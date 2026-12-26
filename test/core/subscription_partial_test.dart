import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:teapodstream/core/models/connections_bundle.dart';
import 'package:teapodstream/core/models/vpn_config.dart';
import 'package:teapodstream/core/services/config_repository.dart';
import 'package:teapodstream/core/services/config_storage_service.dart';
import 'package:teapodstream/core/services/log_service.dart';
import 'package:teapodstream/core/services/settings_service.dart';
import 'package:teapodstream/core/services/storage_secure_service.dart';
import 'package:teapodstream/core/services/subscription_service.dart';
import 'package:teapodstream/providers/config_provider.dart';
import 'package:teapodstream/providers/settings_provider.dart';

class _Secure extends StorageSecureService {
  String? raw;
  _Secure(ConfigState initial) {
    final payload = jsonEncode(initial.toJson());
    raw = jsonEncode({
      'payload': payload,
      'sha256': sha256.convert(utf8.encode(payload)).toString(),
    });
  }
  @override
  Future<String?> readConnectionsSnapshot() async => raw;
  @override
  Future<void> writeConnectionsSnapshot(String json) async => raw = json;
}

class _Settings extends SettingsNotifier {
  @override
  Future<AppSettings> build() async => const AppSettings();
}

class _HwidSettings extends SettingsNotifier {
  @override
  Future<AppSettings> build() async =>
      const AppSettings(hwidEnabled: true, subUserAgent: 'Custom-UA/1');
}

class _Recording extends SubscriptionService {
  HwidDeviceInfo? hwid;
  String? userAgent;
  @override
  Future<SubscriptionFetchResult> fetchSubscription(
    String url, {
    bool allowSelfSigned = false,
    HwidDeviceInfo? hwid,
    String? userAgent,
  }) async {
    this.hwid = hwid;
    this.userAgent = userAgent;
    return SubscriptionFetchResult(
      configs: [_trojan('fetched')],
      profileTitle: 'Provider',
      expireAt: DateTime(2027),
      totalBytes: 100,
      announce: 'news',
    );
  }
}

class _Remote extends SubscriptionService {
  Object Function() next;
  _Remote(this.next);
  @override
  Future<SubscriptionFetchResult> fetchSubscription(
    String url, {
    bool allowSelfSigned = false,
    HwidDeviceInfo? hwid,
    String? userAgent,
  }) async {
    final value = next();
    if (value is SubscriptionFetchResult) return value;
    throw value;
  }
}

VpnConfig _trojan(String name) => VpnConfig(
  id: name,
  name: name,
  protocol: VpnProtocol.trojan,
  address: '$name.example.test',
  port: 443,
  uuid: '',
  password: 'secret-$name',
  security: VpnSecurity.tls,
  transport: VpnTransport.tcp,
  createdAt: DateTime(2026),
);

Future<String> _serve(String body) async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  addTearDown(() => server.close(force: true));
  server.listen((request) async {
    request.response.write(body);
    await request.response.close();
  });
  return 'http://127.0.0.1:${server.port}/sub';
}

String _url(String id) => 'https://sub.example.test/$id?token=private-token';

class _Controlled extends SubscriptionService {
  final requests = <String>[];
  final failures = <String>{};
  final waiting = <String, Completer<void>>{};
  final started = Completer<void>();

  @override
  Future<SubscriptionFetchResult> fetchSubscription(
    String url, {
    bool allowSelfSigned = false,
    HwidDeviceInfo? hwid,
    String? userAgent,
  }) async {
    final id = Uri.parse(url).pathSegments.single;
    requests.add(id);
    final gate = waiting[id];
    if (gate != null) {
      if (!started.isCompleted) started.complete();
      await gate.future;
    }
    if (failures.contains(id)) throw FormatException('Bad response from $url');
    final config = _trojan('server-$id');
    return SubscriptionFetchResult(
      configs: [config, if (id == 'partial') config],
      skippedItems: id == 'partial' ? 1 : 0,
      totalBytes: 256,
    );
  }
}

ConfigState _subscriptions(List<String> ids) => ConfigState(
  subscriptions: [
    for (final id in ids)
      Subscription(
        id: id,
        name: 'private-name-$id',
        url: _url(id),
        createdAt: DateTime(2026),
      ),
  ],
  configs: [for (final id in ids) _trojan(id).copyWith(subscriptionId: id)],
);

Future<ProviderContainer> _catalog(
  _Controlled remote,
  List<String> ids, {
  Future<HwidDeviceInfo?> Function()? hwid,
  _Secure? storage,
}) async {
  final container = ProviderContainer(
    overrides: [
      configRepositoryProvider.overrideWithValue(
        ConfigRepository(secure: storage ?? _Secure(_subscriptions(ids))),
      ),
      subscriptionServiceProvider.overrideWithValue(remote),
      if (hwid == null)
        settingsProvider.overrideWith(_Settings.new)
      else ...[
        settingsProvider.overrideWith(_HwidSettings.new),
        hwidInfoProvider.overrideWithValue(hwid),
      ],
      configValidationProvider.overrideWithValue((_) async {}),
    ],
  );
  addTearDown(container.dispose);
  await container.read(configProvider.future);
  return container;
}

void main() {
  for (final automatic in [true, false]) {
    test(
      '${automatic ? 'background' : 'manual'} batch skips old URLs and removed entries',
      () async {
        final remote = _Controlled();
        final gate = remote.waiting['first'] = Completer<void>();
        final c = await _catalog(remote, ['first', 'old', 'deleted']);
        final notifier = c.read(configProvider.notifier);
        final pending = automatic
            ? notifier.refreshStaleSubscriptions()
            : notifier.refreshSubscriptions();
        await remote.started.future;
        await notifier.renameSubscription('first', 'Renamed');
        await notifier.replaceSubscriptionUrl('old', _url('new'));
        await notifier.removeSubscription('deleted');
        gate.complete();
        final summary = await pending;
        expect(summary.updated, 1);
        expect(summary.superseded, 2);
        expect(summary.failed, isEmpty);
        expect(remote.requests, ['first', 'new']);
        final state = c.read(configProvider).requireValue;
        expect(state.subscriptions.map((s) => s.url), [
          _url('first'),
          _url('new'),
        ]);
        expect(state.subscriptions.first.name, 'Renamed');
        expect(state.subscriptions.last.totalBytes, 256);
        expect(
          state.configs.map((c) => c.name),
          unorderedEquals(['server-first', 'server-new']),
        );
      },
    );
  }

  test(
    'obsolete single request cannot touch a new subscription with the same URL',
    () async {
      final remote = _Controlled();
      final c = await _catalog(remote, ['old']);
      final notifier = c.read(configProvider.notifier);
      final stale = c.read(configProvider).requireValue.subscriptions.single;
      await notifier.removeSubscription(stale.id);
      await notifier.addSubscriptionFromUrl(stale.url);
      final result = await notifier.refreshSubscription(
        stale,
        allowSelfSigned: true,
      );
      expect(result.applied, isFalse);
      expect(result.configs, 0);
      expect(remote.requests, ['old']);
      expect(
        c.read(configProvider).requireValue.subscriptions.single.id,
        isNot(stale.id),
      );
    },
  );

  test(
    'deletion during device lookup stops the request before dispatch',
    () async {
      final remote = _Controlled();
      final started = Completer<void>();
      final device = Completer<HwidDeviceInfo?>();
      final c = await _catalog(
        remote,
        ['old'],
        hwid: () {
          started.complete();
          return device.future;
        },
      );
      final notifier = c.read(configProvider.notifier);
      final pending = notifier.refreshSubscriptions();
      await started.future;
      await notifier.removeSubscription('old');
      device.complete(null);
      expect((await pending).superseded, 1);
      expect(remote.requests, isEmpty);
    },
  );

  test(
    'a replaced subscription is not retried or reported as a failed refresh',
    () async {
      final remote = _Controlled()..failures.add('old');
      final gate = remote.waiting['old'] = Completer<void>();
      final c = await _catalog(remote, ['old']);
      final notifier = c.read(configProvider.notifier);
      final pending = notifier.refreshSubscriptions();
      await remote.started.future;
      final replaced = await notifier.replaceSubscriptionUrl(
        'old',
        _url('new'),
      );
      expect(replaced.applied, isTrue);
      gate.complete();
      final summary = await pending;
      expect(summary.superseded, 1);
      expect(summary.failed, isEmpty);
      expect(summary.updated, 0);
      expect(
        c.read(configProvider).requireValue.subscriptions.single.url,
        _url('new'),
      );
    },
  );

  test(
    'a failure deleted while the next download runs drops out of the retry list',
    () async {
      final remote = _Controlled()..failures.add('first');
      final gate = remote.waiting['second'] = Completer<void>();
      final c = await _catalog(remote, ['first', 'second']);
      final notifier = c.read(configProvider.notifier);
      final pending = notifier.refreshSubscriptions();
      await remote.started.future;
      await notifier.removeSubscription('first');
      gate.complete();
      final summary = await pending;
      expect(summary.failed, isEmpty);
      expect(summary.updated, 1);
      expect(summary.superseded, 1);
    },
  );

  test(
    'latest URL edit wins, background requests cannot override it',
    () async {
      final remote = _Controlled();
      final gate = remote.waiting['slow'] = Completer<void>();
      final c = await _catalog(remote, ['first', 'second']);
      final notifier = c.read(configProvider.notifier);
      final pending = notifier.replaceSubscriptionUrl('first', _url('slow'));
      await remote.started.future;
      final summary = await notifier.refreshStaleSubscriptions();
      expect(summary.superseded, 1);
      final changed = await notifier.replaceSubscriptionUrl(
        'first',
        _url('new'),
      );
      expect(changed.applied, isTrue);
      gate.complete();
      expect((await pending).applied, isFalse);
      final staleEdit = await notifier.replaceSubscriptionUrl(
        'first',
        _url('stale'),
        expectedUrl: _url('first'),
      );
      expect(staleEdit.applied, isFalse);
      expect(remote.requests, ['slow', 'second', 'new']);
      expect(
        c.read(configProvider).requireValue.subscriptions.first.url,
        _url('new'),
      );
      await expectLater(
        notifier.replaceSubscriptionUrl('first', _url('second')),
        throwsException,
      );
      expect(remote.requests, ['slow', 'second', 'new']);
    },
  );

  test(
    'commit checks the stored version even if the provider has not reloaded',
    () async {
      final remote = _Controlled();
      final gate = remote.waiting['old'] = Completer<void>();
      final storage = _Secure(_subscriptions(['old']));
      final c = await _catalog(remote, [], storage: storage);
      final notifier = c.read(configProvider.notifier);
      final pending = notifier.refreshSubscription(
        c.read(configProvider).requireValue.subscriptions.single,
      );
      await remote.started.future;
      await ConfigRepository(secure: storage).commit((state) => ConfigState());
      gate.complete();
      expect((await pending).applied, isFalse);
      expect(c.read(configProvider).requireValue.subscriptions, isEmpty);
    },
  );

  test(
    'batch counts actual commits and retries only still-current failures without leaking URLs',
    () async {
      final remote = _Controlled()
        ..failures.addAll(['error', 'changed', 'gone']);
      final c = await _catalog(remote, ['partial', 'error', 'changed', 'gone']);
      final notifier = c.read(configProvider.notifier);
      final first = await notifier.refreshSubscriptions();
      expect(first.updated, 1);
      expect(first.skippedConfigs, 2);
      expect(first.failed.map((s) => s.id), ['error', 'changed', 'gone']);
      await Future<void>.delayed(const Duration(milliseconds: 250));
      final logs = c.read(logServiceProvider).map((e) => e.message).join(' ');
      expect(logs, contains('Проверьте адрес'));
      expect(logs, isNot(contains('private-')));
      expect(logs, isNot(contains('https://')));
      expect(
        c
            .read(configProvider)
            .requireValue
            .configsBySubscription['error']!
            .single
            .id,
        'error',
      );

      remote.failures.clear();
      await notifier.replaceSubscriptionUrl('changed', _url('new'));
      await notifier.removeSubscription('gone');
      remote.requests.clear();
      final retry = await notifier.refreshSubscriptions(only: first.failed);
      expect(retry.updated, 1);
      expect(retry.superseded, 2);
      expect(retry.failed, isEmpty);
      expect(remote.requests, ['error']);
      final repeated = await notifier.refreshSubscriptions(only: first.failed);
      expect(repeated.superseded, 3);
      expect(remote.requests, ['error']);
    },
  );

  test(
    'unsupported and malformed lines are skipped, comments ignored',
    () async {
      final url = await _serve(
        [
          '#profile-title: Provider',
          'trojan://secret@good.example.test:443',
          'tuic://uuid:pass@other.example.test:443',
          'invalid://entry',
          'vless://@empty-uuid.example.test:443',
        ].join('\n'),
      );
      final result = await SubscriptionService().fetchSubscription(url);
      expect(result.configs.map((c) => c.address), ['good.example.test']);
      expect(result.skippedItems, 3);
    },
  );

  test('a document without any usable entry is still rejected', () async {
    final url = await _serve('tuic://uuid:pass@x.example.test:443\nnope');
    await expectLater(
      SubscriptionService().fetchSubscription(url),
      throwsFormatException,
    );
  });

  test('one bad managed item does not discard the others', () async {
    final good = {
      'remarks': 'good',
      'outbounds': [
        {
          'tag': 'proxy',
          'protocol': 'trojan',
          'settings': {
            'servers': [
              {'address': 'managed.example.test', 'port': 443, 'password': 'p'},
            ],
          },
        },
        {'tag': 'direct', 'protocol': 'freedom'},
      ],
    };
    final url = await _serve(
      jsonEncode([
        good,
        'not an object',
        {'remarks': 'empty', 'outbounds': []},
      ]),
    );
    final result = await SubscriptionService().fetchSubscription(url);
    expect(result.configs.single.name, 'good');
    expect(result.skippedItems, 2);
  });

  test(
    'refresh keeps entries the core accepts and reports the rejected ones',
    () async {
      final secure = _Secure(ConfigState());
      final container = ProviderContainer(
        overrides: [
          configRepositoryProvider.overrideWithValue(
            ConfigRepository(secure: secure),
          ),
          subscriptionServiceProvider.overrideWithValue(
            _Remote(
              () => SubscriptionFetchResult(
                configs: [_trojan('accepted'), _trojan('rejected')],
                skippedItems: 1,
              ),
            ),
          ),
          settingsProvider.overrideWith(_Settings.new),
          configValidationProvider.overrideWithValue((config) async {
            if (config.name == 'rejected') {
              throw const FormatException('core rejected');
            }
          }),
        ],
      );
      addTearDown(container.dispose);
      await container.read(configProvider.future);
      final result = await container
          .read(configProvider.notifier)
          .addSubscriptionFromUrl('https://sub.example.test/s');
      expect(result.configs, 1);
      expect(result.skipped, 2);
      final state = await container.read(configProvider.future);
      expect(state.configs.map((c) => c.name), ['accepted']);
    },
  );

  test('a failed background refresh is logged and keeps old data', () async {
    final initial = ConfigState(
      configs: [_trojan('working').copyWith(subscriptionId: 'sub')],
      subscriptions: [
        Subscription(
          id: 'sub',
          name: 'Provider',
          url: 'https://sub.example.test/s',
          createdAt: DateTime(2026),
        ),
      ],
    );
    final secure = _Secure(initial);
    final container = ProviderContainer(
      overrides: [
        configRepositoryProvider.overrideWithValue(
          ConfigRepository(secure: secure),
        ),
        subscriptionServiceProvider.overrideWithValue(
          _Remote(() => const SocketException('unreachable')),
        ),
        settingsProvider.overrideWith(_Settings.new),
        configValidationProvider.overrideWithValue((_) async {}),
      ],
    );
    addTearDown(container.dispose);
    container.listen(logServiceProvider, (_, _) {});
    await container.read(configProvider.future);
    await container.read(configProvider.notifier).refreshStaleSubscriptions();
    await Future<void>.delayed(const Duration(milliseconds: 250));
    final logs = container.read(logServiceProvider);
    expect(
      logs.map((e) => e.message),
      contains(contains('Не удалось связаться с сервером')),
    );
    final state = await container.read(configProvider.future);
    expect(state.configs.single.name, 'working');
  });

  test(
    'importing a subscription link sends HWID and User-Agent and keeps metadata',
    () async {
      final remote = _Recording();
      final container = ProviderContainer(
        overrides: [
          configRepositoryProvider.overrideWithValue(
            ConfigRepository(secure: _Secure(ConfigState())),
          ),
          subscriptionServiceProvider.overrideWithValue(remote),
          settingsProvider.overrideWith(_HwidSettings.new),
          configValidationProvider.overrideWithValue((_) async {}),
          hwidInfoProvider.overrideWithValue(
            () async => const HwidDeviceInfo(
              deviceId: 'device-1',
              deviceModel: 'Pixel',
              osVersion: 34,
            ),
          ),
        ],
      );
      addTearDown(container.dispose);
      await container.read(configProvider.future);
      final notifier = container.read(configProvider.notifier);
      final plan = await notifier.prepareImport(
        ConnectionsBundle(
          exportedAt: DateTime(2026),
          subscriptionUrls: ['https://sub.example.test/s'],
        ),
      );
      expect(remote.hwid?.deviceId, 'device-1');
      expect(remote.userAgent, 'Custom-UA/1');
      await notifier.applyImport(plan);
      final sub = (await container.read(
        configProvider.future,
      )).subscriptions.single;
      expect(sub.expireAt, DateTime(2027));
      expect(sub.totalBytes, 100);
      expect(sub.announce, 'news');
    },
  );
}
