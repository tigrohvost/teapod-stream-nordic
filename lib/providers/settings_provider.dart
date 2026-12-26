import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../core/services/settings_service.dart';
import 'profile_provider.dart';

class SettingsNotifier extends AsyncNotifier<AppSettings> {
  final _service = SettingsService();

  @override
  FutureOr<AppSettings> build() {
    // The active profile is the single source of truth. Switching, refreshing
    // and saving it must all expose a consistent pair of profile and settings.
    final ready = ref.watch(profileProvider.future);
    final snapshot = ref.read(profileProvider).asData?.value;
    if (snapshot != null) {
      return snapshot.activeProfile?.settings ?? _service.load();
    }
    return ready.then<AppSettings>(
      (profiles) => profiles.activeProfile?.settings ?? _service.load(),
    );
  }

  Future<bool> save(AppSettings settings, {String? expectedProfileId}) async {
    final profile = ref.read(profileProvider).asData?.value;
    final base = state.asData?.value;
    if (profile == null ||
        profile.isReadonly ||
        base == null ||
        state.isLoading ||
        (expectedProfileId != null &&
            profile.activeProfileId != expectedProfileId)) {
      return false;
    }

    try {
      await _service.save(
        settings,
        profileId: profile.activeProfileId,
        base: base,
      );
    } on StateError {
      // The queued write may have been rejected after locking the profile.
      if (ref.mounted) await ref.read(profileProvider.notifier).reload();
      return false;
    }
    if (!ref.mounted) return false;
    await ref.read(profileProvider.notifier).reload();
    if (!ref.mounted) return false;
    final current = ref.read(profileProvider).asData?.value;
    if (current == null ||
        current.activeProfileId != profile.activeProfileId ||
        current.isReadonly ||
        current.activeProfile == null) {
      return false;
    }
    return true;
  }

  Future<void> cleanGhostPackages(Set<String> installedPackages) async {
    final current = state.maybeWhen(data: (d) => d, orElse: () => null);
    if (current == null || installedPackages.isEmpty) return;
    final newIncluded = current.includedPackages.intersection(
      installedPackages,
    );
    final newExcluded = current.excludedPackages.intersection(
      installedPackages,
    );
    if (newIncluded.length == current.includedPackages.length &&
        newExcluded.length == current.excludedPackages.length) {
      return;
    }
    await save(
      current.copyWith(
        includedPackages: newIncluded,
        excludedPackages: newExcluded,
      ),
    );
  }

  Future<void> toggleExcludedPackage(String package) async {
    final current = state.maybeWhen(data: (d) => d, orElse: () => null);
    if (current == null) return;
    final excluded = Set<String>.from(current.excludedPackages);
    if (excluded.contains(package)) {
      excluded.remove(package);
    } else {
      excluded.add(package);
    }
    await save(current.copyWith(excludedPackages: excluded));
  }
}

final settingsProvider = AsyncNotifierProvider<SettingsNotifier, AppSettings>(
  SettingsNotifier.new,
);
