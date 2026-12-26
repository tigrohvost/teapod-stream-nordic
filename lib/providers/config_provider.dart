import 'dart:async';
import 'dart:io';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../core/interfaces/vpn_engine.dart';
import '../protocols/xray/xray_engine.dart';
import 'package:uuid/uuid.dart';
import '../core/models/vpn_config.dart';
import '../core/models/pinned_ref.dart';
import '../core/models/connections_bundle.dart';
import '../core/models/config_state.dart';
import '../core/services/config_storage_service.dart';
import '../core/services/config_repository.dart';
import '../core/services/import_service.dart';
import '../core/services/subscription_service.dart';
import '../core/services/device_service.dart';
import '../core/services/log_service.dart';
import '../core/services/settings_service.dart';
import 'settings_provider.dart';
export '../core/models/config_state.dart';
export '../core/services/import_service.dart'
    show ImportPlan, ImportConnectionsResult;

/// Outcome of a subscription add/refresh: usable entries and how many of the
/// document's entries were left out (unsupported, malformed or rejected).
class SubscriptionRefreshResult {
  final int configs;
  final int skipped;
  final bool applied;
  const SubscriptionRefreshResult({
    required this.configs,
    required this.skipped,
  }) : applied = true;

  const SubscriptionRefreshResult.superseded()
    : configs = 0,
      skipped = 0,
      applied = false;
}

class SubscriptionRefreshSummary {
  final int updated;
  final int superseded;
  final int skippedConfigs;

  /// Keep the failed snapshots for retry, never print their URLs or titles.
  final List<Subscription> failed;

  const SubscriptionRefreshSummary({
    required this.updated,
    required this.superseded,
    required this.skippedConfigs,
    required this.failed,
  });
}

class _ObsoleteSubscription implements Exception {
  const _ObsoleteSubscription();
}

class _DuplicateSubscriptionUrl implements Exception {}

// Low-level errors may contain credentials, query strings or a whole profile.
String subscriptionFailureMessage(Object error) => switch (error) {
  _DuplicateSubscriptionUrl() =>
    'Этот адрес уже используется другой подпиской.',
  UntrustedCertificateException() ||
  HandshakeException() => 'Не удалось проверить сертификат сервера.',
  TimeoutException() => 'Сервер не ответил вовремя.',
  SocketException() => 'Не удалось связаться с сервером.',
  FormatException() => 'Проверьте адрес и формат подписки.',
  _ => 'Не удалось обновить подписку. Попробуйте ещё раз.',
};

final configRepositoryProvider = Provider((ref) => ConfigRepository());

/// Device identity for providers that limit devices (X-Hwid headers).
final hwidInfoProvider = Provider<Future<HwidDeviceInfo?> Function()>(
  (ref) => DeviceService.getHwidInfo,
);
final subscriptionServiceProvider = Provider((ref) => SubscriptionService());
final configValidationProvider = Provider<Future<void> Function(VpnConfig)>(
  (ref) => (config) async {
    if (Platform.isAndroid && config.rawXrayConfig != null) {
      await XrayEngine().validate(
        config,
        const VpnEngineOptions(
          socksPort: 10808,
          httpPort: 0,
          socksUser: '',
          socksPassword: '',
        ),
      );
    }
  },
);

class ConfigNotifier extends AsyncNotifier<ConfigState> {
  // Newer requests supersede older responses. A background refresh must
  // never displace an in-progress URL replacement.
  final _inFlight = <String, ({Object ticket, bool replacing})>{};
  ConfigRepository get _repository => ref.read(configRepositoryProvider);
  ImportService get _validator =>
      ImportService(validateConfig: ref.read(configValidationProvider));
  Future<void> _validate(VpnConfig config) => _validator.validate(config);

  /// Drops invalid entries; fails only when nothing usable remains.
  Future<(List<VpnConfig>, int)> _usable(
    SubscriptionFetchResult fetched,
  ) async {
    final checked = await _validator.validateEach(fetched.configs);
    if (checked.valid.isEmpty) {
      throw SubscriptionService.rejection(
        checked.firstError,
        'Подписка не содержит корректных подключений',
      );
    }
    return (checked.valid, fetched.skippedItems + checked.invalid);
  }

  /// Every subscription download sends the user's HWID and User-Agent
  /// settings, whichever screen or import channel started it.
  Future<SubscriptionFetchResult> Function(String) _fetcher({
    bool allowSelfSigned = false,
    void Function()? beforeRequest,
  }) {
    Future<(AppSettings, HwidDeviceInfo?)>? identity;
    Future<(AppSettings, HwidDeviceInfo?)> resolve() async {
      final settings = await ref.read(settingsProvider.future);
      final hwid = settings.hwidEnabled
          ? await ref.read(hwidInfoProvider)()
          : null;
      return (settings, hwid);
    }

    return (url) async {
      final (settings, hwid) = await (identity ??= resolve());
      beforeRequest?.call();
      return ref
          .read(subscriptionServiceProvider)
          .fetchSubscription(
            url,
            allowSelfSigned: allowSelfSigned,
            hwid: hwid,
            userAgent: settings.subUserAgent,
          );
    };
  }

  void _logSkipped(int skipped) {
    if (skipped == 0) return;
    ref
        .read(logServiceProvider.notifier)
        .addWarning(
          'При обновлении подписки пропущено подключений — $skipped '
          '(неподдерживаемые или некорректные)',
          source: 'subscription',
        );
  }

  @override
  Future<ConfigState> build() async {
    var state = await _repository.load();
    _reportRecovery();
    if (state.configs.any((c) => c.probeStatus == ProbeStatus.running)) {
      // The app was killed mid-batch: those results will never arrive.
      ConfigState settle(ConfigState s) => s.copyWith(
        configs: [
          for (final c in s.configs)
            c.probeStatus == ProbeStatus.running
                ? c.copyWith(probeStatus: ProbeStatus.unknown)
                : c,
        ],
      );
      try {
        state = await _repository.commit(settle);
      } catch (_) {
        state = settle(state);
      }
    }
    return state;
  }

  /// A recovered snapshot must be visible, not silently replaced.
  void _reportRecovery() {
    final notice = _repository.takeRecoveryNotice();
    if (notice == null) return;
    ref.read(logServiceProvider.notifier).addError(notice, source: 'storage');
  }

  Future<void> _commit(ConfigState Function(ConfigState) update) async {
    await future;
    final next = await _repository.commit(update);
    _reportRecovery();
    if (ref.mounted && next.revision >= (state.value?.revision ?? -1)) {
      state = AsyncData(next);
    }
  }

  Future<void> togglePin(VpnConfig c) => _commit((current) {
    final pin = PinnedRef(subscriptionId: c.subscriptionId, name: c.name);
    final pins = [...current.pins];
    if (!pins.remove(pin)) pins.add(pin);
    return current.copyWith(pins: pins);
  });

  Future<void> unpin(PinnedRef pin) =>
      _commit((c) => c.copyWith(pins: c.pins.where((p) => p != pin).toList()));
  Future<void> addConfig(VpnConfig config) => addConfigs([config]);
  Future<void> addConfigs(List<VpnConfig> configs) async {
    for (final config in configs) {
      await _validate(config);
    }
    await _commit((c) {
      final keys = c.configs.map((e) => e.connectionIdentity).toSet();
      return c.copyWith(
        configs: [
          ...c.configs,
          ...configs.where((e) => keys.add(e.connectionIdentity)),
        ],
      );
    });
  }

  Future<void> removeConfig(String id) => _commit(
    (c) => c.copyWith(
      configs: c.configs.where((e) => e.id != id).toList(),
      clearActive: c.activeConfigId == id,
    ),
  );

  Future<void> setActiveConfig(String? id) => _commit((c) {
    if (id != null && !c.configs.any((e) => e.id == id)) return c;
    return c.copyWith(
      activeConfigId: id,
      clearActive: id == null,
      clearActiveSub: true,
    );
  });

  Future<void> setActiveSubscription(String? id) => _commit((c) {
    if (id != null && !c.subscriptions.any((s) => s.id == id)) return c;
    return c.copyWith(activeSubscriptionId: id, clearActiveSub: id == null);
  });

  Future<void> updateConfig(VpnConfig updated) async {
    await _validate(updated);
    await _commit(
      (c) => c.copyWith(
        configs: c.configs
            .map((e) => e.id == updated.id ? updated : e)
            .toList(),
      ),
    );
  }

  /// Explicit additions may create a subscription. Refreshes must always
  /// carry the original snapshot, including when reusing a failed request.
  Future<SubscriptionRefreshResult> addSubscriptionFromUrl(
    String url, {
    String? name,
    bool allowSelfSigned = false,
  }) async {
    final original = (await future).subscriptions
        .where((s) => s.url == url)
        .firstOrNull;
    return _downloadSubscription(
      url,
      original,
      name: name,
      allowSelfSigned: allowSelfSigned,
    );
  }

  Future<SubscriptionRefreshResult> refreshSubscription(
    Subscription original, {
    bool allowSelfSigned = false,
  }) => _downloadSubscription(
    original.url,
    original,
    allowSelfSigned: allowSelfSigned,
  );

  Future<SubscriptionRefreshResult> replaceSubscriptionUrl(
    String id,
    String url, {
    String? expectedUrl,
  }) async {
    final original = (await future).subscriptions
        .where((s) => s.id == id)
        .firstOrNull;
    if (original == null ||
        (expectedUrl != null && original.url != expectedUrl)) {
      return const SubscriptionRefreshResult.superseded();
    }
    return _downloadSubscription(url, original);
  }

  static bool _sameSubscription(
    ConfigState current,
    Subscription original, {
    bool editing = false,
  }) => current.subscriptions.any(
    (s) =>
        s.id == original.id &&
        s.url == original.url &&
        s.createdAt == original.createdAt &&
        (editing || s.lastFetchedAt == original.lastFetchedAt),
  );

  Future<SubscriptionRefreshResult> _downloadSubscription(
    String url,
    Subscription? original, {
    String? name,
    bool allowSelfSigned = false,
  }) async {
    const superseded = SubscriptionRefreshResult.superseded();
    final replacing = original != null && original.url != url;
    final key = original?.id ?? 'add:$url';

    // Re-reading by URL alone would recreate a deleted or replaced entry.
    // Also skip retries when the same entry has already refreshed elsewhere.
    bool matches(ConfigState current) => original == null
        ? !current.subscriptions.any((s) => s.url == url)
        : _sameSubscription(current, original, editing: replacing);
    void checkDuplicate(ConfigState current) {
      if (replacing && current.subscriptions.any((s) => s.url == url)) {
        throw _DuplicateSubscriptionUrl();
      }
    }

    final initial = await future;
    if (!matches(initial) ||
        (!replacing && _inFlight[key]?.replacing == true)) {
      return superseded;
    }
    if (!ImportService.validUrl(url)) {
      throw const FormatException('Неверный URL подписки');
    }
    checkDuplicate(initial);
    final request = (ticket: Object(), replacing: replacing);
    _inFlight[key] = request;
    bool isCurrent() =>
        ref.mounted && _inFlight[key] == request && matches(state.requireValue);

    try {
      final fetched = await _fetcher(
        allowSelfSigned: allowSelfSigned,
        beforeRequest: () {
          // User settings and device identity may have taken time to load.
          final pending = _inFlight[key];
          if (!ref.mounted ||
              pending == null ||
              !matches(state.requireValue) ||
              (pending != request && (pending.replacing || replacing))) {
            throw const _ObsoleteSubscription();
          }
          checkDuplicate(state.requireValue);
        },
      )(url);
      if (!isCurrent()) return superseded;
      final (usable, skipped) = await _usable(fetched);
      var result = superseded;
      await _commit((current) {
        if (_inFlight[key] != request || !matches(current)) return current;
        checkDuplicate(current);
        final existing = current.subscriptions
            .where((s) => s.id == original?.id)
            .firstOrNull;
        final subId = existing?.id ?? const Uuid().v4();
        final old = {
          for (final c in current.configs.where(
            (c) => c.subscriptionId == subId,
          ))
            c.connectionIdentity: c,
        };
        final keys = <String>{};
        final fresh = usable.where((c) => keys.add(c.connectionIdentity)).map((
          c,
        ) {
          final previous = old[c.connectionIdentity];
          return c.copyWith(
            id: previous?.id,
            subscriptionId: subId,
            latencyMs: previous?.latencyMs,
            lastPingedAt: previous?.lastPingedAt,
            probeStatus: previous?.probeStatus ?? ProbeStatus.unknown,
            lastSuccessfulLatencyMs: previous?.lastSuccessfulLatencyMs,
            lastSuccessfulPingAt: previous?.lastSuccessfulPingAt,
          );
        }).toList();
        final sub = Subscription(
          id: subId,
          name:
              name ??
              existing?.name ??
              fetched.profileTitle ??
              Uri.parse(url).host,
          url: url,
          createdAt: existing?.createdAt ?? DateTime.now(),
          lastFetchedAt: DateTime.now(),
          expireAt: fetched.expireAt,
          uploadBytes: fetched.uploadBytes,
          downloadBytes: fetched.downloadBytes,
          totalBytes: fetched.totalBytes,
          announce: fetched.announce,
          announceUrl: fetched.announceUrl,
        );
        final active = current.activeConfig;
        final carried = active?.subscriptionId == subId
            ? matchRefreshedConfig(active!, fresh)?.id
            : current.activeConfigId;
        result = SubscriptionRefreshResult(
          configs: fresh.length,
          skipped: skipped + usable.length - fresh.length,
        );
        return current.copyWith(
          configs: [
            ...current.configs.where((c) => c.subscriptionId != subId),
            ...fresh,
          ],
          subscriptions: [
            for (final item in current.subscriptions)
              item.id == subId ? sub : item,
            if (existing == null) sub,
          ],
          activeConfigId:
              carried ??
              (active == null && original == null ? fresh.first.id : null),
          clearActive: active != null && carried == null,
        );
      });
      if (ref.mounted) _logSkipped(result.skipped);
      return result;
    } on _ObsoleteSubscription {
      return superseded;
    } catch (_) {
      if (!isCurrent()) return superseded;
      rethrow;
    } finally {
      if (_inFlight[key] == request) _inFlight.remove(key);
    }
  }

  Future<void> renameSubscription(String id, String name) => _commit(
    (c) => c.copyWith(
      subscriptions: c.subscriptions
          .map((s) => s.id == id ? s.copyWith(name: name) : s)
          .toList(),
    ),
  );

  Future<void> removeSubscription(String id) async {
    await _commit((c) {
      _inFlight.remove(id);
      return c.copyWith(
        configs: c.configs.where((e) => e.subscriptionId != id).toList(),
        subscriptions: c.subscriptions.where((s) => s.id != id).toList(),
        clearActive: c.activeConfig?.subscriptionId == id,
        clearActiveSub: c.activeSubscriptionId == id,
      );
    });
  }

  Future<SubscriptionRefreshSummary> refreshSubscriptions({
    List<Subscription>? only,
  }) async {
    final targets = only ?? (await future).subscriptions;
    var updated = 0, superseded = 0, skippedConfigs = 0;
    final failed = <Subscription>[];
    for (final sub in targets) {
      if (!ref.mounted) break;
      try {
        final result = await refreshSubscription(sub);
        if (result.applied) {
          updated++;
          skippedConfigs += result.skipped;
        } else {
          superseded++;
        }
      } catch (error) {
        if (!ref.mounted) break;
        failed.add(sub);
        ref
            .read(logServiceProvider.notifier)
            .addWarning(
              'Обновление подписки. ${subscriptionFailureMessage(error)}',
              source: 'subscription',
            );
      }
    }
    // An early failure can become obsolete while later items are downloading.
    if (ref.mounted && failed.isNotEmpty) {
      final current = state.requireValue;
      final before = failed.length;
      failed.removeWhere((sub) => !_sameSubscription(current, sub));
      superseded += before - failed.length;
    }
    return SubscriptionRefreshSummary(
      updated: updated,
      superseded: superseded,
      skippedConfigs: skippedConfigs,
      failed: List.unmodifiable(failed),
    );
  }

  Future<SubscriptionRefreshSummary> refreshStaleSubscriptions({
    int intervalHours = 6,
  }) async {
    final current = await future;
    final cutoff = DateTime.now().subtract(Duration(hours: intervalHours));
    return refreshSubscriptions(
      only: [
        for (final sub in current.subscriptions)
          if (sub.lastFetchedAt == null || sub.lastFetchedAt!.isBefore(cutoff))
            sub,
      ],
    );
  }

  static VpnConfig? matchRefreshedConfig(
    VpnConfig old,
    List<VpnConfig> fresh,
  ) =>
      fresh
          .where((c) => c.connectionIdentity == old.connectionIdentity)
          .firstOrNull ??
      fresh
          .where(
            (c) =>
                c.name == old.name &&
                c.address == old.address &&
                c.port == old.port,
          )
          .firstOrNull ??
      fresh.where((c) => c.name == old.name).firstOrNull ??
      fresh
          .where((c) => c.address == old.address && c.port == old.port)
          .firstOrNull;

  Future<ImportPlan> prepareImport(
    ConnectionsBundle bundle, {
    bool allowSelfSigned = false,
    bool activateSingle = false,
  }) => ImportService(
    validateConfig: ref.read(configValidationProvider),
    fetchSubscription: _fetcher(allowSelfSigned: allowSelfSigned),
  ).prepare(bundle, activateSingle: activateSingle);

  Future<ImportConnectionsResult> applyImport(ImportPlan plan) async {
    late ImportConnectionsResult result;
    await _commit((c) {
      final applied = ImportService.apply(c, plan);
      result = applied.$2;
      return applied.$1;
    });
    return result;
  }

  Future<ImportConnectionsResult> importBundle(ConnectionsBundle bundle) async {
    final plan = await prepareImport(bundle);
    if (plan.invalidItems > 0) {
      throw const FormatException('Набор содержит некорректные подключения');
    }
    return applyImport(plan);
  }

  Future<void> markProbes(
    Set<String> identities,
    ProbeStatus status,
    DateTime started,
  ) async {
    // Managed-only groups produce empty batches; don't rewrite the snapshot.
    if (identities.isEmpty) return;
    await _markProbes(identities, status, started);
  }

  Future<void> _markProbes(
    Set<String> identities,
    ProbeStatus status,
    DateTime started,
  ) => _commit(
    (c) => c.copyWith(
      configs: c.configs
          .map(
            (config) =>
                identities.contains(config.connectionIdentity) &&
                    !(config.lastPingedAt?.isAfter(started) ?? false)
                ? config.copyWith(
                    probeStatus: status,
                    latencyMs: null,
                    lastPingedAt: started,
                  )
                : config,
          )
          .toList(),
    ),
  );

  Future<void> batchUpdatePingResults(
    Map<String, int?> results,
    DateTime pingedAt,
  ) async {
    if (results.isEmpty) return;
    await _applyPingResults(results, pingedAt);
  }

  Future<void> _applyPingResults(
    Map<String, int?> results,
    DateTime pingedAt,
  ) => _commit(
    (c) => c.copyWith(
      configs: c.configs.map((config) {
        final key = config.connectionIdentity;
        if (!results.containsKey(key) ||
            (config.lastPingedAt?.isAfter(pingedAt) ?? false)) {
          return config;
        }
        final ms = results[key];
        return config.copyWith(
          latencyMs: ms,
          lastPingedAt: pingedAt,
          probeStatus: ms == null ? ProbeStatus.failed : ProbeStatus.success,
          lastSuccessfulLatencyMs: ms,
          lastSuccessfulPingAt: ms == null ? null : pingedAt,
        );
      }).toList(),
    ),
  );

  Future<void> reorderSubscriptions(int oldIndex, int newIndex) => _commit((c) {
    final subs = [...c.subscriptions];
    if (oldIndex < newIndex) newIndex--;
    subs.insert(newIndex, subs.removeAt(oldIndex));
    return c.copyWith(subscriptions: subs);
  });

  Future<void> reorderGroupConfigs(String? subId, int oldIndex, int newIndex) =>
      _commit((c) {
        final group = c.configs
            .where((e) => e.subscriptionId == subId)
            .toList();
        if (oldIndex < newIndex) newIndex--;
        group.insert(newIndex, group.removeAt(oldIndex));
        final all = [...c.configs];
        final first = all.indexWhere((e) => e.subscriptionId == subId);
        all.removeWhere((e) => e.subscriptionId == subId);
        all.insertAll(first < 0 ? all.length : first, group);
        return c.copyWith(configs: all);
      });
}

final configProvider = AsyncNotifierProvider<ConfigNotifier, ConfigState>(
  ConfigNotifier.new,
);

/// Ordering for automatic selection and "sort by ping":
/// 1. a fresh successful probe, by its latency;
/// 2. the last successful latency we know (probe running, stale or
///    cancelled), by that latency;
/// 3. everything else.
/// Ties keep the provider's order (use [sortByProbe]); never an identity
/// hash, which made the choice arbitrary while probes were running.
int compareProbeResults(VpnConfig a, VpnConfig b, DateTime now) {
  int? lastKnown(VpnConfig c) =>
      c.probeStatus == ProbeStatus.failed ? null : c.lastSuccessfulLatencyMs;
  int rank(VpnConfig c) => c.hasFreshProbe(now)
      ? 0
      : lastKnown(c) != null
      ? 1
      : 2;
  final ra = rank(a), rb = rank(b);
  if (ra != rb) return ra.compareTo(rb);
  return switch (ra) {
    0 => a.latencyMs!.compareTo(b.latencyMs!),
    1 => lastKnown(a)!.compareTo(lastKnown(b)!),
    _ => 0,
  };
}

/// Stable [compareProbeResults] sort: equal entries keep the provider order.
List<VpnConfig> sortByProbe(Iterable<VpnConfig> configs, DateTime now) {
  final indexed = configs.indexed.toList()
    ..sort((a, b) {
      final byProbe = compareProbeResults(a.$2, b.$2, now);
      return byProbe != 0 ? byProbe : a.$1.compareTo(b.$1);
    });
  return [for (final (_, config) in indexed) config];
}

final effectiveConfigProvider = Provider<VpnConfig?>((ref) {
  final cs = ref.watch(configProvider).value;
  if (cs == null) return null;
  if (cs.activeSubscriptionId != null) {
    final group = cs.configs
        .where((c) => c.subscriptionId == cs.activeSubscriptionId)
        .toList();
    final healthy = group.where((c) => c.probeStatus != ProbeStatus.failed);
    // If every probe failed (e.g. measured while offline) still offer the
    // provider's first server instead of disabling connect.
    return sortByProbe(
      healthy.isEmpty ? group : healthy,
      DateTime.now(),
    ).firstOrNull;
  }
  return cs.activeConfig;
});
