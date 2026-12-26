import 'dart:convert';
import 'dart:math';
import 'package:flutter/services.dart';
import '../../core/constants/app_constants.dart';
import '../../core/interfaces/vpn_engine.dart';
import '../../core/models/vpn_config.dart';
import '../../core/models/vpn_log_entry.dart';
import 'xray_config_builder.dart';

/// XrayEngine is a thin MethodChannel client — it sends commands to the native
/// Android VPN service and nothing else. All state, stats, and log events are
/// delivered via EventChannel and processed directly by VpnNotifier.
class XrayEngine implements VpnEngine {
  static const _channel = MethodChannel(AppConstants.methodChannel);

  @override
  String get protocolName => 'xray';

  @override
  Future<void> connect(
    VpnConfig config,
    VpnEngineOptions options, {
    int revision = 0,
    String? fingerprint,
  }) async {
    final plan = XrayConfigBuilder.plan(config, options, revision: revision);
    await _channel.invokeMethod('connect', {
      'xrayConfig': plan.xrayJson,
      'schemaVersion': 1,
      'planInfo': jsonEncode({
        'schemaVersion': 1,
        'revision': plan.revision,
        'source': plan.source,
        'mode': plan.mode,
        'appliedSettings': plan.appliedSettings,
        'unsupportedSettings': plan.unsupportedSettings,
        'fingerprint': fingerprint,
        // Local state only. No server name, URI or credentials in planInfo.
        'serverIdentity': config.connectionIdentity,
      }),
      'socksPort': options.socksPort,
      'socksUser': options.socksUser,
      'socksPassword': options.socksPassword,
      'excludedPackages': options.excludedPackages.toList(),
      'includedPackages': options.includedPackages.toList(),
      'vpnMode': options.vpnMode.name,
      'proxyOnly': options.proxyOnly,
      'showNotification': options.showNotification,
      'killSwitch': options.killSwitch,
      'allowIcmp': options.allowIcmp,
      'blockQuic': options.blockQuic,
      'ipv6Enabled': options.ipv6Enabled,
      'mtu': options.mtu,
      if (config.ssPrefix != null) 'ssPrefix': config.ssPrefix,
    });
  }

  Future<void> validate(VpnConfig config, VpnEngineOptions options) async {
    final plan = XrayConfigBuilder.plan(config, options);
    await _channel.invokeMethod<void>('validateConfig', {
      'schemaVersion': 1,
      'xrayConfig': plan.xrayJson,
      'vpnMode': options.vpnMode.name,
      'includedPackages': options.includedPackages.toList(),
      'proxyOnly': options.proxyOnly,
      'ssPrefix': config.ssPrefix,
    });
  }

  @override
  Future<void> disconnect() async {
    await _channel.invokeMethod('disconnect');
  }

  @override
  Future<int?> pingConfig(VpnConfig config) async {
    if (config.rawXrayConfig != null ||
        config.protocol == VpnProtocol.hysteria2 ||
        config.transport == VpnTransport.quic ||
        config.address.isEmpty) {
      return null;
    }
    try {
      final result = await _channel.invokeMethod<int>('ping', {
        'address': config.address,
        'port': config.port,
      });
      return result;
    } catch (_) {
      return null;
    }
  }

  @override
  bool supportsConfig(VpnConfig config) => true;

  Future<Map<String, String>> getBinaryVersions() async {
    try {
      final result = await _channel.invokeMethod<Map>('getBinaryVersions');
      if (result != null) {
        return Map<String, String>.from(result);
      }
    } catch (_) {}
    return {'xray': '—', 'tun2socks': '—'};
  }

  /// Generate cryptographically random SOCKS credentials.
  static ({String user, String password}) generateSocksCredentials() {
    const chars =
        'abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789';
    final rng = Random.secure();
    String randomString(int len) =>
        List.generate(len, (_) => chars[rng.nextInt(chars.length)]).join();

    return (
      user: 'u${randomString(8)}',
      password: randomString(AppConstants.socksAuthPasswordLength),
    );
  }

  /// An old or incomplete local plan should not hide a running service.
  static Map<String, dynamic> decodePlan(Object? data) {
    if (data is! String) return const {};
    try {
      final plan = jsonDecode(data);
      if (plan is! Map<String, dynamic>) return const {};
      return {
        for (final key in ['serverIdentity', 'fingerprint', 'source'])
          if (plan[key] is String) key: plan[key],
        if (plan['revision'] is int) 'revision': plan['revision'],
      };
    } on FormatException {
      return const {};
    }
  }

  /// Get current VPN state with SOCKS credentials (for sync on app start).
  /// Reports `disconnected` when the service can't be queried.
  Future<NativeVpnState> getVpnState() async =>
      await queryVpnState() ??
      (
        state: VpnState.disconnected,
        rawState: 'disconnected',
        socksPort: 0,
        socksUser: '',
        socksPassword: '',
        connectedAtMs: 0,
        sessionId: 0,
        mode: 'unknown',
        plan: const <String, dynamic>{},
      );

  /// Like [getVpnState], but null when the query itself failed — so callers
  /// don't mistake a channel error for a disconnect.
  Future<NativeVpnState?> queryVpnState() async {
    try {
      final result = await _channel.invokeMethod<Map<Object?, Object?>>(
        'getState',
      );
      if (result != null) {
        final stateStr = result['state'] as String? ?? 'disconnected';
        return (
          state: _parseState(stateStr),
          rawState: stateStr,
          socksPort: result['socksPort'] as int? ?? 0,
          socksUser: result['socksUser'] as String? ?? '',
          socksPassword: result['socksPassword'] as String? ?? '',
          connectedAtMs: (result['connectedAtMs'] as num?)?.toInt() ?? 0,
          sessionId: (result['sessionId'] as num?)?.toInt() ?? 0,
          mode: result['mode'] as String? ?? 'unknown',
          plan: decodePlan(result['planInfo']),
        );
      }
    } catch (_) {}
    return null;
  }

  /// JSON snapshot of tun2socks state (counters, per-connection activity).
  /// Empty string when the tunnel is not running.
  Future<String> getTunnelDiag() async {
    try {
      return await _channel.invokeMethod<String>('getTunnelDiag') ?? '';
    } catch (_) {
      return '';
    }
  }

  /// Returns the absolute path to the native log file (filesDir/vpn_log.txt).
  Future<String?> getLogFilePath() async {
    try {
      return await _channel.invokeMethod<String>('getLogFilePath');
    } catch (_) {
      return null;
    }
  }

  /// Read persisted log file from native filesDir.
  Future<List<VpnLogEntry>> getLogs() async {
    try {
      final lines = await _channel.invokeMethod<List<Object?>>('getLogs');
      if (lines == null) throw const FormatException();
      return lines
          .whereType<String>()
          .map((line) {
            final idx1 = line.indexOf('|');
            final idx2 = line.indexOf('|', idx1 + 1);
            if (idx1 < 0 || idx2 < 0) return null;
            final ts = int.tryParse(line.substring(0, idx1));
            // Skip one corrupt timestamp without discarding valid neighbours.
            if (ts == null || ts < 0 || ts > 8640000000000000) return null;
            final levelStr = line.substring(idx1 + 1, idx2);
            final message = line.substring(idx2 + 1);
            final level = LogLevel.values.firstWhere(
              (e) => e.name == levelStr,
              orElse: () => LogLevel.info,
            );
            return VpnLogEntry(
              timestamp: DateTime.fromMillisecondsSinceEpoch(ts),
              level: level,
              message: message,
              source: 'xray',
            );
          })
          .whereType<VpnLogEntry>()
          .toList();
    } catch (_) {
      throw PlatformException(
        code: 'LOG_READ_FAILED',
        message: 'Не удалось прочитать сохранённый журнал.',
      );
    }
  }

  /// Clear the persisted log file on native side.
  Future<void> clearLogs() async {
    try {
      await _channel.invokeMethod<void>('clearLogs');
    } catch (_) {
      throw PlatformException(
        code: 'LOG_CLEAR_FAILED',
        message: 'Не удалось полностью очистить журнал.',
      );
    }
  }

  /// Get current stats (for background polling).
  Future<({int upload, int download, int uploadSpeed, int downloadSpeed})>
  getStats() async {
    try {
      final result = await _channel.invokeMethod<Map<Object?, Object?>>(
        'getStats',
      );
      if (result != null) {
        return (
          upload: (result['upload'] as num?)?.toInt() ?? 0,
          download: (result['download'] as num?)?.toInt() ?? 0,
          uploadSpeed: (result['uploadSpeed'] as num?)?.toInt() ?? 0,
          downloadSpeed: (result['downloadSpeed'] as num?)?.toInt() ?? 0,
        );
      }
    } catch (_) {}
    return (upload: 0, download: 0, uploadSpeed: 0, downloadSpeed: 0);
  }

  /// Get stats history for chart.
  Future<List<Map<String, int>>> getStatsHistory() async {
    try {
      final result = await _channel.invokeMethod<List<Object?>>(
        'getStatsHistory',
      );
      if (result != null) {
        return result
            .whereType<Map<Object?, Object?>>()
            .map(
              (m) => {
                'uploadSpeed': (m['uploadSpeed'] as num?)?.toInt() ?? 0,
                'downloadSpeed': (m['downloadSpeed'] as num?)?.toInt() ?? 0,
              },
            )
            .toList();
      }
    } catch (_) {}
    return [];
  }

  VpnState _parseState(String s) => switch (s) {
    'awaitingPermission' => VpnState.awaitingPermission,
    'stopBlocked' => VpnState.stopBlocked,
    'connecting' => VpnState.connecting,
    'reconnecting' => VpnState.recovering,
    'connected' => VpnState.connected,
    'disconnecting' => VpnState.disconnecting,
    'disconnected' => VpnState.disconnected,
    'error' => VpnState.error,
    'blocked' => VpnState.blocked,
    _ => VpnState.disconnected,
  };
}

/// Native service state as returned by the `getState` method call.
typedef NativeVpnState = ({
  VpnState state,
  String rawState,
  int socksPort,
  String socksUser,
  String socksPassword,
  int connectedAtMs,
  int sessionId,
  String mode,
  Map<String, dynamic> plan,
});
