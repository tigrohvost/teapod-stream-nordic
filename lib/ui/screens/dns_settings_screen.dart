import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/models/dns_config.dart';
import '../../core/services/settings_service.dart';
import '../../providers/profile_provider.dart';
import '../../providers/settings_provider.dart';
import '../theme/app_colors.dart';
import '../theme/app_theme.dart';
import '../widgets/hero_panel.dart';
import '../widgets/settings_shared.dart';

class DnsSettingsScreen extends ConsumerWidget {
  const DnsSettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile = ref.watch(profileProvider);
    final settings = ref.watch(settingsProvider);
    if (profile.hasError || settings.hasError) {
      return Scaffold(
        appBar: AppBar(title: const Text('DNS')),
        body: const Center(child: Text('Не удалось загрузить настройки')),
      );
    }
    if (profile.isLoading || settings.isLoading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    final active = profile.requireValue;
    return _DnsEditor(
      // Never carry an unsaved DNS draft into another profile.
      key: ValueKey((active.activeProfileId, active.isReadonly)),
      profileId: active.activeProfileId,
      locked: active.isReadonly,
      settings: settings.requireValue,
    );
  }
}

class _DnsEditor extends ConsumerStatefulWidget {
  final AppSettings settings;
  final String profileId;
  final bool locked;

  const _DnsEditor({
    super.key,
    required this.settings,
    required this.profileId,
    required this.locked,
  });

  @override
  ConsumerState<_DnsEditor> createState() => _DnsEditorState();
}

class _DnsEditorState extends ConsumerState<_DnsEditor> {
  late String _selectedPreset = widget.settings.dnsPreset;
  late String _customType = widget.settings.customDnsType;
  late final _customCtrl = TextEditingController(
    text: widget.settings.customDnsAddress,
  );
  late DnsMode _dnsMode = widget.settings.dnsMode;
  late DnsQueryStrategy _strategy = widget.settings.dnsQueryStrategy;
  bool _saving = false;
  String? _addressError;

  @override
  void dispose() {
    _customCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (widget.locked || _saving) return;
    final address = _customCtrl.text.trim();
    if (_selectedPreset == 'custom' && address.isEmpty) {
      setState(() => _addressError = 'Введите адрес DNS-сервера');
      return;
    }
    setState(() => _saving = true);
    final saved = await saveProfileSettings(
      context,
      ref,
      widget.profileId,
      (s) => s.copyWith(
        dnsPreset: _selectedPreset,
        customDnsAddress: address.isEmpty ? s.customDnsAddress : address,
        customDnsType: _customType,
        dnsMode: _dnsMode,
        dnsQueryStrategy: _strategy,
      ),
    );
    if (!mounted) return;
    setState(() => _saving = false);
    if (saved && ModalRoute.of(context)?.isCurrent == true) {
      Navigator.pop(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).extension<TeapodTokens>()!;
    final currentLabel =
        DnsServerConfig.presets.firstWhere(
              (p) => p['value'] == _selectedPreset,
              orElse: () => {'label': _selectedPreset},
            )['label']
            as String;
    return Scaffold(
      appBar: AppBar(
        title: const Text('DNS'),
        actions: [
          if (!widget.locked)
            TextButton(
              onPressed: _saving ? null : _save,
              child: Text(
                _saving ? 'Сохранение…' : 'Сохранить',
                style: AppTheme.sans(size: 15, color: t.accentText),
              ),
            ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: EdgeInsets.zero,
          children: [
            if (widget.locked) const ReadonlyProfileNotice(),
            HeroPanel(t: t, tagline: 'НАСТРОЙКИ · DNS', title: currentLabel),
            SetSectionHeader(t: t, addr: '0x05', label: 'mode'),
            SetInlineField(
              t: t,
              label: 'Режим DNS',
              child: SetSegSquare(
                t: t,
                value: _dnsMode.name,
                locked: widget.locked,
                opts: const [('proxy', 'VPN'), ('direct', 'Напрямую')],
                onChanged: (v) =>
                    setState(() => _dnsMode = DnsMode.values.byName(v)),
              ),
            ),
            SetInlineField(
              t: t,
              label: 'Версия IP для DNS-запросов',
              child: SetSegSquare(
                t: t,
                value: _strategy.name,
                locked: widget.locked,
                opts: const [
                  ('ipv4Only', 'IPv4'),
                  ('ipv6Only', 'IPv6'),
                  ('auto', 'Авто'),
                ],
                onChanged: (v) => setState(
                  () => _strategy = DnsQueryStrategy.values.byName(v),
                ),
              ),
            ),
            SetSectionHeader(t: t, addr: '0x10', label: 'preset'),
            for (final p in DnsServerConfig.presets)
              ListTile(
                enabled: !widget.locked && !_saving,
                selected: _selectedPreset == p['value'],
                selectedTileColor: t.accentFade,
                leading: Icon(
                  _selectedPreset == p['value']
                      ? Icons.radio_button_checked
                      : Icons.radio_button_unchecked,
                  color: _selectedPreset == p['value']
                      ? t.accentText
                      : t.textDim,
                ),
                title: Text(
                  p['label'] as String,
                  style: AppTheme.sans(size: 14, color: t.text),
                ),
                onTap: () =>
                    setState(() => _selectedPreset = p['value'] as String),
              ),
            if (_selectedPreset == 'custom') ...[
              SetSectionHeader(t: t, addr: '0x20', label: 'custom'),
              SetInlineField(
                t: t,
                label: 'Протокол',
                child: SetSegSquare(
                  t: t,
                  value: _customType,
                  locked: widget.locked,
                  opts: const [('udp', 'UDP'), ('doh', 'DoH'), ('dot', 'DoT')],
                  onChanged: (v) => setState(() => _customType = v),
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(20),
                child: TextField(
                  controller: _customCtrl,
                  readOnly: widget.locked || _saving,
                  autocorrect: false,
                  enableSuggestions: false,
                  style: AppTheme.mono(size: 13, color: t.text),
                  onChanged: (_) {
                    if (_addressError != null) {
                      setState(() => _addressError = null);
                    }
                  },
                  decoration: InputDecoration(
                    labelText: 'Адрес сервера',
                    errorText: _addressError,
                    errorMaxLines: 2,
                    hintText: _customType == 'doh'
                        ? 'https://1.1.1.1/dns-query'
                        : '1.1.1.1',
                    border: const OutlineInputBorder(
                      borderRadius: BorderRadius.zero,
                    ),
                  ),
                ),
              ),
            ],
            const SizedBox(height: 32),
          ],
        ),
      ),
    );
  }
}
