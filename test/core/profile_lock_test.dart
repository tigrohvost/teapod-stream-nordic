import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:teapodstream/providers/profile_provider.dart';
import 'package:teapodstream/providers/settings_provider.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:teapodstream/core/models/profile.dart';
import 'package:teapodstream/core/services/profile_storage_service.dart';
import 'package:teapodstream/core/services/settings_service.dart';

const _initial = AppSettings(mtu: 1500);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'cold settings load without widgets and follow the active profile',
    () async {
      FlutterSecureStorage.setMockInitialValues({});
      SharedPreferences.setMockInitialValues({});
      final profiles = ProfileStorageService();
      await profiles.commit(
        (s) => (
          profiles: [
            for (final name in ['a', 'b'])
              Profile(
                id: name,
                name: name,
                createdAt: DateTime(2026),
                settings: AppSettings(autoConnect: name == 'a'),
              ),
          ],
          activeProfileId: 'a',
          revision: s.revision,
        ),
      );
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final first = await container
          .read(settingsProvider.future)
          .timeout(const Duration(seconds: 5));
      expect(first.autoConnect, isTrue);
      await container.read(profileProvider.notifier).switchProfile('b');
      expect(
        (await container.read(settingsProvider.future)).autoConnect,
        isFalse,
      );
    },
  );

  test('queued writes cannot mutate a profile locked before commit', () async {
    FlutterSecureStorage.setMockInitialValues({});
    SharedPreferences.setMockInitialValues({});
    final storage = ProfileStorageService();
    await storage.commit(
      (s) => (
        profiles: [
          Profile(
            id: 'a',
            name: 'A',
            settings: _initial,
            createdAt: DateTime(2026),
          ),
        ],
        activeProfileId: 'a',
        revision: s.revision,
      ),
    );
    final change = SettingsService().save(
      _initial.copyWith(mtu: 1400),
      profileId: 'a',
    );
    final rejection = expectLater(change, throwsStateError);
    await storage.commit(
      (s) => (
        profiles: [s.profiles.first.copyWith(readonly: true)],
        activeProfileId: 'a',
        revision: s.revision,
      ),
    );
    await rejection;
    final after = await storage.load();
    expect(after.revision, 2);
    expect(after.profiles.first.settings.mtu, 1500);
    // A read-only profile can still be activated and mirrored at boot.
    await SettingsService().save(_initial, updateProfile: false);
    expect((await storage.load()).revision, 2);
  });
}
