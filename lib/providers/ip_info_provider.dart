import 'dart:convert';
import 'dart:async';
import 'settings_provider.dart';
import '../core/services/bounded_download.dart';
import 'dart:io';
import 'package:flutter/foundation.dart' show protected;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:socks5_proxy/socks.dart';
import 'vpn_provider.dart';

class IpInfo {
  final String ip;
  final String country;
  final String countryCode;

  const IpInfo({
    required this.ip,
    required this.country,
    required this.countryCode,
  });
}

class IpInfoNotifier extends AsyncNotifier<IpInfo?> {
  @override
  Future<IpInfo?> build() async {
    // Only the lookup toggle: any other settings change must not re-query.
    final enabled = ref.watch(
      settingsProvider.select((s) => s.value?.ipLookupEnabled ?? false),
    );
    if (!enabled) return null;
    // The notifier also adopts connections started from the Quick Settings
    // tile. Never ask a stale native session for its IP while disconnecting.
    final proxy = ref.watch(
      vpnProvider.select(
        (v) => v.isConnected
            ? (
                v.activeSocksPort,
                v.activeSocksUser,
                v.activeSocksPassword,
                v.activeSession,
              )
            : null,
      ),
    );
    if (proxy == null || proxy.$1 <= 0) return null;
    return fetch(
      socksPort: proxy.$1,
      socksUser: proxy.$2,
      socksPassword: proxy.$3,
    );
  }

  @protected
  Future<IpInfo?> fetch({
    required int socksPort,
    required String socksUser,
    required String socksPassword,
  }) async {
    if (socksPort <= 0) return null;
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 10);
    ref.onDispose(() => client.close(force: true));
    final deadline = Timer(
      const Duration(seconds: 20),
      () => client.close(force: true),
    );
    if (socksPort > 0) {
      SocksTCPClient.assignToHttpClient(client, [
        ProxySettings(
          InternetAddress.loopbackIPv4,
          socksPort,
          username: socksUser.isNotEmpty ? socksUser : null,
          password: socksUser.isNotEmpty ? socksPassword : null,
        ),
      ]);
    }
    try {
      final req = await client
          .getUrl(Uri.parse('https://api.country.is/'))
          .timeout(const Duration(seconds: 10));
      req.headers.set(HttpHeaders.userAgentHeader, 'TeapodStream');
      final resp = await req.close().timeout(const Duration(seconds: 10));
      if (resp.statusCode != 200) {
        throw HttpException(
          'Сервис определения IP ответил HTTP ${resp.statusCode}',
        );
      }
      final body = await readBoundedBody(resp, maxBytes: 65536);
      final json = jsonDecode(body) as Map<String, dynamic>;
      if (json['ip'] is! String || json['country'] is! String) {
        throw const FormatException('Неверный ответ сервиса IP');
      }
      return IpInfo(
        ip: json['ip'] as String,
        country: json['country'] as String,
        countryCode: json['country'] as String,
      );
    } finally {
      deadline.cancel();
      client.close(force: true);
    }
  }
}

final ipInfoProvider = AsyncNotifierProvider<IpInfoNotifier, IpInfo?>(
  IpInfoNotifier.new,
  // An optional lookup is retried explicitly from the home screen.
  retry: (_, _) => null,
);
