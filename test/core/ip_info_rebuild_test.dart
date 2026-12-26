import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:teapodstream/core/interfaces/vpn_engine.dart';
import 'package:teapodstream/core/services/settings_service.dart';
import 'package:teapodstream/providers/ip_info_provider.dart';
import 'package:teapodstream/providers/settings_provider.dart';
import 'package:teapodstream/providers/vpn_provider.dart';

class _Settings extends SettingsNotifier {
  @override
  Future<AppSettings> build() async =>
      const AppSettings(ipLookupEnabled: false);

  void set(AppSettings settings) => state = AsyncData(settings);
}

class _CountingIp extends IpInfoNotifier {
  static int builds = 0;
  @override
  Future<IpInfo?> build() {
    builds++;
    return super.build();
  }
}

class _Vpn extends VpnNotifier {
  @override
  VpnState2 build() => const VpnState2(
    connectionState: VpnState.connected,
    activeSocksPort: 10808,
    activeSession: (sessionId: 1, connectedAtMs: 100),
  );

  void adopt(int id, int start) {
    state = state.copyWith(activeSession: (sessionId: id, connectedAtMs: start));
  }
}

class _DelayedIp extends IpInfoNotifier {
  final requests = <Completer<IpInfo?>>[];

  @override
  Future<IpInfo?> fetch({
    required int socksPort,
    required String socksUser,
    required String socksPassword,
  }) {
    final request = Completer<IpInfo?>();
    requests.add(request);
    return request.future;
  }
}

void main() {
  test('handover refreshes IP even when SOCKS details are reused', () async {
    final ip = _DelayedIp();
    final vpn = _Vpn();
    final container = ProviderContainer(
      overrides: [
        vpnProvider.overrideWith(() => vpn),
        settingsProvider.overrideWith(_Settings.new),
        ipInfoProvider.overrideWith(() => ip),
      ],
    );
    addTearDown(container.dispose);
    final settings = await container.read(settingsProvider.future);
    (container.read(settingsProvider.notifier) as _Settings).set(
      settings.copyWith(ipLookupEnabled: true),
    );
    container.listen(ipInfoProvider, (_, _) {});
    expect(ip.requests, hasLength(1));
    vpn.adopt(2, 100);
    await container.pump();
    expect(ip.requests, hasLength(2));
    vpn.adopt(2, 200);
    await container.pump();
    expect(ip.requests, hasLength(3));
    vpn.adopt(2, 200);
    await container.pump();
    expect(ip.requests, hasLength(3));
    const current = IpInfo(ip: '192.0.2.1', country: 'XX', countryCode: 'XX');
    ip.requests.last.complete(current);
    expect(await container.read(ipInfoProvider.future), current);
    ip.requests.first.complete(null);
    ip.requests[1].complete(null);
    await container.pump();
    expect(container.read(ipInfoProvider).value, current);
  });

  test('unrelated settings changes do not re-run the IP lookup', () async {
    final container = ProviderContainer(
      overrides: [
        settingsProvider.overrideWith(_Settings.new),
        ipInfoProvider.overrideWith(_CountingIp.new),
      ],
    );
    addTearDown(container.dispose);
    container.listen(ipInfoProvider, (_, _) {});
    final settings = await container.read(settingsProvider.future);
    await container.read(ipInfoProvider.future);
    final before = _CountingIp.builds;

    final notifier = container.read(settingsProvider.notifier) as _Settings;
    notifier.set(settings.copyWith(socksPort: settings.socksPort + 1));
    await Future<void>.delayed(Duration.zero);
    expect(_CountingIp.builds, before);

    notifier.set(settings.copyWith(ipLookupEnabled: false, socksPort: 1081));
    await Future<void>.delayed(Duration.zero);
    expect(_CountingIp.builds, before);
  });
}
