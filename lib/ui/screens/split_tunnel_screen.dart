import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/models/app_info.dart';
import '../../core/services/settings_service.dart';
import '../../providers/app_icon_provider.dart';
import '../../providers/apps_provider.dart';
import '../../providers/settings_provider.dart';
import '../../providers/profile_provider.dart';
import '../theme/app_colors.dart';
import '../theme/app_theme.dart';
import '../widgets/hero_panel.dart';
import '../widgets/settings_shared.dart';

class SplitTunnelScreen extends ConsumerStatefulWidget {
  const SplitTunnelScreen({super.key});

  @override
  ConsumerState<SplitTunnelScreen> createState() => _SplitTunnelScreenState();
}

class _SplitTunnelScreenState extends ConsumerState<SplitTunnelScreen> {
  String _search = '';
  bool _hideSystemApps = true;
  String? _cleanedProfile;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).extension<TeapodTokens>()!;
    final appsAsync = ref.watch(installedAppsProvider);
    final profile = ref.watch(profileProvider);
    final settings = ref.watch(settingsProvider);
    if (profile.hasError || settings.hasError) {
      return Scaffold(
        appBar: AppBar(title: const Text('Приложения')),
        body: const Center(child: Text('Не удалось загрузить настройки')),
      );
    }
    if (profile.isLoading || settings.isLoading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    final active = profile.requireValue;
    final profileId = active.activeProfileId;
    final locked = active.isReadonly;
    final s = settings.requireValue;
    final isOnlySelected = s.vpnMode == VpnMode.onlySelected;
    final packages = isOnlySelected ? s.includedPackages : s.excludedPackages;
    Future<bool> update(AppSettings Function(AppSettings) edit) =>
        saveProfileSettings(context, ref, profileId, edit);

    void togglePackage(String name) {
      update((current) {
        final only = current.vpnMode == VpnMode.onlySelected;
        final next = Set.of(
          only ? current.includedPackages : current.excludedPackages,
        );
        if (!next.add(name)) next.remove(name);
        return only
            ? current.copyWith(includedPackages: next)
            : current.copyWith(excludedPackages: next);
      });
    }

    return Scaffold(
      appBar: AppBar(title: const Text('Приложения')),
      body: SafeArea(
        child: CustomScrollView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          slivers: [
            SliverToBoxAdapter(
              child: Column(
                children: [
                  if (locked) const ReadonlyProfileNotice(),
                  HeroPanel(
                    t: t,
                    tagline: 'ПРИЛОЖЕНИЯ · SPLIT-TUNNEL',
                    title: 'APPS',
                    subtitle: Text(
                      isOnlySelected
                          ? '${packages.length} выбрано · только эти приложения'
                          : '${packages.length} исключено · остальные приложения',
                      style: AppTheme.mono(
                        size: 11,
                        color: t.textDim,
                        letterSpacing: 0.5,
                      ),
                    ),
                  ),
                  SetRowToggle(
                    t: t,
                    title: 'Сплит-туннелирование',
                    hint: s.proxyOnly
                        ? 'В режиме прокси список приложений не применяется'
                        : !s.splitTunnelingEnabled
                        ? 'Выключено. Список не применяется'
                        : isOnlySelected && packages.isEmpty
                        ? 'Для подключения выберите хотя бы одно приложение'
                        : isOnlySelected
                        ? 'VPN только для выбранных приложений'
                        : 'Выбранные приложения работают без VPN',
                    value: s.splitTunnelingEnabled,
                    locked: locked,
                    onChange: (v) => update(
                      (current) => current.copyWith(splitTunnelingEnabled: v),
                    ),
                  ),
                  SetInlineField(
                    t: t,
                    label: 'Режим VPN',
                    child: SetSegSquare(
                      t: t,
                      locked: locked,
                      value: s.vpnMode.name,
                      opts: const [
                        ('onlySelected', 'ТОЛЬКО'),
                        ('allExcept', 'КРОМЕ'),
                      ],
                      onChanged: (v) => update(
                        (current) =>
                            current.copyWith(vpnMode: VpnMode.values.byName(v)),
                      ),
                    ),
                  ),
                  // ── Search ────────────────────────────────────────────
                  Container(
                    padding: const EdgeInsets.fromLTRB(20, 10, 20, 10),
                    decoration: BoxDecoration(
                      border: Border(bottom: BorderSide(color: t.lineSoft)),
                    ),
                    child: Container(
                      decoration: BoxDecoration(
                        border: Border.all(color: t.line),
                      ),
                      child: TextField(
                        style: AppTheme.mono(size: 12, color: t.text),
                        onChanged: (v) =>
                            setState(() => _search = v.toLowerCase()),
                        decoration: InputDecoration(
                          hintText: 'поиск приложений...',
                          hintStyle: AppTheme.mono(
                            size: 11,
                            color: t.textMuted,
                          ),
                          prefixIcon: Icon(
                            Icons.search_rounded,
                            size: 16,
                            color: t.textMuted,
                          ),
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 10,
                          ),
                          isDense: true,
                          border: InputBorder.none,
                        ),
                      ),
                    ),
                  ),
                  // ── Hide system apps toggle ────────────────────────────
                  GestureDetector(
                    onTap: () =>
                        setState(() => _hideSystemApps = !_hideSystemApps),
                    child: Container(
                      padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
                      decoration: BoxDecoration(
                        border: Border(bottom: BorderSide(color: t.line)),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(
                            child: Text(
                              'Скрыть системные приложения',
                              style: AppTheme.sans(size: 13, color: t.text),
                            ),
                          ),
                          _SquareCheckbox(t: t, value: _hideSystemApps),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
            appsAsync.when(
              loading: () => SliverToBoxAdapter(
                child: Center(
                  child: CircularProgressIndicator(
                    color: t.accent,
                    strokeWidth: 1.5,
                  ),
                ),
              ),
              error: (_, _) => const SliverToBoxAdapter(
                child: Center(child: Text('Не удалось загрузить приложения')),
              ),
              data: (apps) {
                // Android also returns an empty list when enumeration fails.
                if (!locked &&
                    apps.isNotEmpty &&
                    _cleanedProfile != profileId) {
                  _cleanedProfile = profileId;
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    if (!mounted) return;
                    final profile = ref.read(profileProvider).asData?.value;
                    if (profile == null ||
                        profile.activeProfileId != profileId ||
                        profile.isReadonly) {
                      return;
                    }
                    ref
                        .read(settingsProvider.notifier)
                        .cleanGhostPackages(
                          apps.map((a) => a.packageName).toSet(),
                        );
                  });
                }
                final filtered =
                    apps
                        .where(
                          (a) =>
                              (!_hideSystemApps || !a.isSystem) &&
                              (_search.isEmpty ||
                                  a.appName.toLowerCase().contains(_search) ||
                                  a.packageName.toLowerCase().contains(
                                    _search,
                                  )),
                        )
                        .toList()
                      ..sort((a, b) {
                        final aSelected = packages.contains(a.packageName);
                        final bSelected = packages.contains(b.packageName);
                        if (aSelected != bSelected) return aSelected ? -1 : 1;
                        return a.appName.compareTo(b.appName);
                      });
                if (filtered.isEmpty) {
                  return SliverToBoxAdapter(
                    child: Center(
                      child: Text(
                        apps.isEmpty
                            ? 'Список приложений недоступен'
                            : 'Приложения не найдены',
                        style: AppTheme.mono(size: 12, color: t.textMuted),
                      ),
                    ),
                  );
                }
                return SliverList.builder(
                  itemCount: filtered.length,
                  itemBuilder: (ctx, i) {
                    final app = filtered[i];
                    return _AppRow(
                      t: t,
                      app: app,
                      isSelected: packages.contains(app.packageName),
                      onToggle: locked
                          ? null
                          : () => togglePackage(app.packageName),
                    );
                  },
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

// ── App row ───────────────────────────────────────────────────────

class _AppRow extends ConsumerWidget {
  final TeapodTokens t;
  final AppInfo app;
  final bool isSelected;
  final VoidCallback? onToggle;

  const _AppRow({
    required this.t,
    required this.app,
    required this.isSelected,
    required this.onToggle,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final iconAsync = ref.watch(appIconProvider(app.packageName));

    return Semantics(
      checked: isSelected,
      enabled: onToggle != null,
      child: GestureDetector(
        onTap: onToggle,
        child: Container(
          padding: const EdgeInsets.fromLTRB(20, 10, 20, 10),
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: t.lineSoft)),
          ),
          child: Row(
            children: [
              // Square checkbox
              Container(
                width: 18,
                height: 18,
                decoration: BoxDecoration(
                  border: Border.all(color: isSelected ? t.accent : t.line),
                  color: isSelected ? t.accent : Colors.transparent,
                ),
                child: isSelected
                    ? Icon(Icons.check, size: 12, color: t.bg)
                    : null,
              ),
              const SizedBox(width: 14),
              // App icon
              SizedBox(
                width: 36,
                height: 36,
                child: iconAsync.when(
                  loading: () => _FallbackIcon(t: t, isSelected: isSelected),
                  error: (_, _) => _FallbackIcon(t: t, isSelected: isSelected),
                  data: (Uint8List? bytes) => bytes != null
                      ? Image.memory(
                          bytes,
                          width: 36,
                          height: 36,
                          errorBuilder: (_, _, _) =>
                              _FallbackIcon(t: t, isSelected: isSelected),
                        )
                      : _FallbackIcon(t: t, isSelected: isSelected),
                ),
              ),
              const SizedBox(width: 12),
              // Labels
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      app.appName,
                      style: AppTheme.sans(
                        size: 13,
                        color: isSelected ? t.text : t.textDim,
                        weight: isSelected
                            ? FontWeight.w500
                            : FontWeight.normal,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      app.packageName,
                      style: AppTheme.mono(
                        size: 10,
                        color: t.textMuted,
                        letterSpacing: 0.3,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _FallbackIcon extends StatelessWidget {
  final TeapodTokens t;
  final bool isSelected;
  const _FallbackIcon({required this.t, required this.isSelected});

  @override
  Widget build(BuildContext context) {
    return Container(
      color: isSelected ? t.accentSoft : t.bgSunken,
      child: Icon(
        Icons.apps_rounded,
        size: 18,
        color: isSelected ? t.accent : t.textMuted,
      ),
    );
  }
}

// ── Square checkbox ───────────────────────────────────────────────

class _SquareCheckbox extends StatelessWidget {
  final TeapodTokens t;
  final bool value;
  const _SquareCheckbox({required this.t, required this.value});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 18,
      height: 18,
      decoration: BoxDecoration(
        border: Border.all(color: value ? t.accent : t.line),
        color: value ? t.accent : Colors.transparent,
      ),
      child: value ? Icon(Icons.check, size: 12, color: t.bg) : null,
    );
  }
}
