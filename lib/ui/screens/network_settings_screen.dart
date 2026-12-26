import '../../providers/config_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/services/settings_service.dart';
import '../../providers/profile_provider.dart';
import '../../providers/settings_provider.dart';
import '../theme/app_colors.dart';
import '../theme/app_theme.dart';
import '../widgets/hero_panel.dart';
import '../widgets/reconnect_banner.dart';
import '../widgets/settings_shared.dart';

/// Экспертные сетевые настройки: SOCKS, TUN, TLS fingerprint, observatory.
class NetworkSettingsScreen extends ConsumerStatefulWidget {
  const NetworkSettingsScreen({super.key});

  @override
  ConsumerState<NetworkSettingsScreen> createState() =>
      _NetworkSettingsScreenState();
}

class _NetworkSettingsScreenState extends ConsumerState<NetworkSettingsScreen> {
  final _socksUserCtrl = TextEditingController();
  final _socksPasswordCtrl = TextEditingController();
  String? _profileId;

  void _syncControllers(String? profileId, AppSettings settings) {
    if (_profileId == profileId) return;
    _profileId = profileId;
    _socksUserCtrl.text = settings.socksUser;
    _socksPasswordCtrl.text = settings.socksPassword;
  }

  @override
  void dispose() {
    _socksUserCtrl.dispose();
    _socksPasswordCtrl.dispose();
    super.dispose();
  }

  static String _fpLabel(TlsFingerprint fp) =>
      fp == TlsFingerprint.defaultFp ? 'DEFAULT' : fp.name.toUpperCase();

  void _showFingerprintPicker(
    BuildContext context,
    AppSettings s,
    String? profileId,
  ) {
    final t = Theme.of(context).extension<TeapodTokens>()!;
    showModalBottomSheet(
      context: context,
      backgroundColor: t.bg,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.zero),
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'tls // fingerprint',
                      style: AppTheme.mono(
                        size: 10,
                        color: t.textMuted,
                        letterSpacing: 1,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Container(height: 1, color: t.line),
            for (final fp in TlsFingerprint.values)
              InkWell(
                onTap: () {
                  saveProfileSettings(
                    context,
                    ref,
                    profileId,
                    (current) => current.copyWith(tlsFingerprint: fp),
                  );
                  Navigator.pop(ctx);
                },
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 20,
                    vertical: 12,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          _fpLabel(fp),
                          style: AppTheme.mono(
                            size: 12,
                            color: fp == s.tlsFingerprint
                                ? t.accentText
                                : t.text,
                            letterSpacing: 0.5,
                          ),
                        ),
                      ),
                      if (fp == s.tlsFingerprint)
                        Text(
                          '●',
                          style: AppTheme.mono(size: 10, color: t.accentText),
                        ),
                    ],
                  ),
                ),
              ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).extension<TeapodTokens>()!;
    final settingsAsync = ref.watch(settingsProvider);
    final profileState = ref
        .watch(profileProvider)
        .maybeWhen(data: (d) => d, orElse: () => null);
    final profileId = profileState?.activeProfileId;
    final locked = profileState?.isReadonly ?? true;
    Future<bool> update(AppSettings Function(AppSettings) edit) =>
        saveProfileSettings(context, ref, profileId, edit);
    final managed = ref.watch(effectiveConfigProvider)?.rawXrayConfig != null;

    return Scaffold(
      body: SafeArea(
        child: settingsAsync.when(
          loading: () => Center(
            child: CircularProgressIndicator(color: t.accent, strokeWidth: 1.5),
          ),
          error: (e, _) => Center(
            child: Text(
              'Ошибка: $e',
              style: AppTheme.mono(size: 12, color: t.danger),
            ),
          ),
          skipLoadingOnRefresh: false,
          data: (s) {
            _syncControllers(profileId, s);
            return Column(
              children: [
                Row(
                  children: [
                    const BackButton(),
                    Expanded(
                      child: Text(
                        'Сеть',
                        style: AppTheme.sans(
                          size: 18,
                          color: t.text,
                          weight: FontWeight.w600,
                        ),
                      ),
                    ),
                    Text(
                      'SOCKS ${s.randomPort ? 'rnd' : s.socksPort}',
                      style: AppTheme.mono(size: 12, color: t.textMuted),
                    ),
                    const SizedBox(width: 16),
                  ],
                ),
                const ReconnectBanner(),
                Expanded(
                  child: ListView(
                    key: ValueKey(profileId),
                    padding: EdgeInsets.zero,
                    children: [
                      if (locked) const ReadonlyProfileNotice(),
                      HeroPanel(
                        t: t,
                        tagline: 'СЕТЬ · SOCKS · TUN',
                        title: 'NETWORK',
                      ),
                      SetSectionHeader(t: t, addr: '0x31', label: 'socks'),
                      SetRowToggle(
                        t: t,
                        title: 'Случайный порт',
                        hint: 'Случайный SOCKS порт при каждом подключении',
                        value: s.randomPort,
                        locked: locked,
                        onChange: (v) =>
                            update((s) => s.copyWith(randomPort: v)),
                      ),
                      if (!s.randomPort)
                        SetInlineField(
                          t: t,
                          label: 'SOCKS5 порт',
                          locked: locked,
                          child: SetNumField(
                            key: const ValueKey('socksPort'),
                            t: t,
                            enabled: !locked,
                            value: s.socksPort,
                            minimum: 1024,
                            maximum: 65535,
                            onSave: (number) => update(
                              (current) => current.copyWith(socksPort: number),
                            ),
                          ),
                        ),
                      SetRowToggle(
                        t: t,
                        title: 'Случайные учётные данные',
                        hint: 'Генерировать случайный логин/пароль SOCKS',
                        value: s.randomCredentials,
                        locked: locked,
                        onChange: (v) =>
                            update((s) => s.copyWith(randomCredentials: v)),
                      ),
                      if (!s.randomCredentials) ...[
                        SetInlineField(
                          t: t,
                          label: 'Логин SOCKS',
                          locked: locked,
                          child: SetCredField(
                            controller: _socksUserCtrl,
                            enabled: !locked,
                            hint: 'без пароля',
                            onChanged: (_) => update(
                              (s) => s.copyWith(
                                socksUser: _socksUserCtrl.text,
                                socksPassword: _socksPasswordCtrl.text,
                              ),
                            ),
                            t: t,
                          ),
                        ),
                        SetInlineField(
                          t: t,
                          label: 'Пароль SOCKS',
                          locked: locked,
                          child: SetCredField(
                            controller: _socksPasswordCtrl,
                            enabled: !locked,
                            hint: 'без пароля',
                            obscureText: true,
                            onChanged: (_) => update(
                              (s) => s.copyWith(
                                socksUser: _socksUserCtrl.text,
                                socksPassword: _socksPasswordCtrl.text,
                              ),
                            ),
                            t: t,
                          ),
                        ),
                      ],
                      SetRowToggle(
                        t: t,
                        title: 'Только прокси',
                        hint: 'Запустить SOCKS прокси без VPN-туннеля',
                        value: s.proxyOnly,
                        locked: locked,
                        onChange: (v) =>
                            update((s) => s.copyWith(proxyOnly: v)),
                      ),
                      SetSectionHeader(t: t, addr: '0x32', label: 'traffic'),
                      SetRowToggle(
                        t: t,
                        title: 'UDP',
                        hint: 'Разрешить UDP-трафик через SOCKS',
                        value: s.enableUdp,
                        locked: locked,
                        onChange: (v) =>
                            update((s) => s.copyWith(enableUdp: v)),
                      ),
                      SetRowToggle(
                        t: t,
                        title: 'ICMP (ping)',
                        hint: 'Разрешить ping-запросы через туннель',
                        value: s.allowIcmp,
                        locked: locked,
                        onChange: (v) =>
                            update((s) => s.copyWith(allowIcmp: v)),
                      ),
                      SetRowToggle(
                        t: t,
                        title: 'Блокировать QUIC',
                        hint:
                            'TUN отвечает на UDP 443 ICMP-ом "порт недоступен": браузер мгновенно падает на TCP вместо ожидания QUIC-таймаута (~55с). Трафик из устройства не уходит.',
                        value: s.blockQuic,
                        locked: locked,
                        onChange: (v) =>
                            update((s) => s.copyWith(blockQuic: v)),
                      ),
                      // TLS fingerprint (uTLS) override
                      Container(
                        padding: const EdgeInsets.fromLTRB(20, 14, 20, 14),
                        decoration: BoxDecoration(
                          border: Border(bottom: BorderSide(color: t.lineSoft)),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'TLS fingerprint',
                                    style: AppTheme.sans(
                                      size: 14,
                                      color: t.text,
                                    ),
                                  ),
                                  const SizedBox(height: 3),
                                  Text(
                                    managed
                                        ? 'Управляется подпиской'
                                        : 'uTLS-маскировка ClientHello (TLS/REALITY)',
                                    style: AppTheme.mono(
                                      size: 10,
                                      color: t.textMuted,
                                      letterSpacing: 0.5,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 16),
                            GestureDetector(
                              onTap: managed
                                  ? null
                                  : locked
                                  ? () => showReadonlySnack(context)
                                  : () => _showFingerprintPicker(
                                      context,
                                      s,
                                      profileId,
                                    ),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 8,
                                ),
                                decoration: BoxDecoration(
                                  border: Border.all(color: t.line),
                                ),
                                child: Text(
                                  _fpLabel(s.tlsFingerprint),
                                  style: AppTheme.mono(
                                    size: 11,
                                    color: locked ? t.textDim : t.accentText,
                                    letterSpacing: 0.5,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      SetRowToggle(
                        t: t,
                        title: 'Показывать внешний IP',
                        hint:
                            'Адрес определяет country.is через прокси. Сбой проверки не меняет статус подключения.',
                        value: s.ipLookupEnabled,
                        locked: locked,
                        onChange: (v) =>
                            update((s) => s.copyWith(ipLookupEnabled: v)),
                      ),
                      SetSectionHeader(t: t, addr: '0x33', label: 'tun'),
                      if (!s.proxyOnly)
                        SetRowToggle(
                          t: t,
                          title: 'IPv6 в туннеле',
                          hint:
                              'Добавить IPv6-адрес на TUN-интерфейс. Включайте только если VPN-сервер имеет IPv6: иначе приложения с IPv6-адресами (Telegram) зависают. При выключении IPv6 блокируется системой без утечек — приложения мгновенно переходят на IPv4.',
                          value: s.ipv6Enabled,
                          locked: locked,
                          onChange: (v) =>
                              update((s) => s.copyWith(ipv6Enabled: v)),
                        ),
                      if (!s.proxyOnly)
                        SetInlineField(
                          t: t,
                          label: 'MTU',
                          locked: locked,
                          child: SetNumField(
                            key: const ValueKey('mtu'),
                            t: t,
                            enabled: !locked,
                            value: s.mtu,
                            minimum: 576,
                            maximum: 9000,
                            onSave: (number) => update(
                              (current) => current.copyWith(mtu: number),
                            ),
                          ),
                        ),
                      SetInlineField(
                        t: t,
                        label: 'Observatory мин. интервал, сек',
                        locked: locked,
                        child: SetNumField(
                          key: const ValueKey('obsProbeIntervalSec'),
                          t: t,
                          enabled: !locked,
                          value: s.obsProbeIntervalSec,
                          minimum: 0,
                          maximum: 86400,
                          onSave: (number) => update(
                            (current) =>
                                current.copyWith(obsProbeIntervalSec: number),
                          ),
                        ),
                      ),
                      const SizedBox(height: 32),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
