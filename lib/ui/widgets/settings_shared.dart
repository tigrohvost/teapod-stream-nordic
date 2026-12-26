import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/services/settings_service.dart';
import '../../providers/profile_provider.dart';
import '../../providers/settings_provider.dart';
import '../theme/app_colors.dart';
import '../theme/app_theme.dart';
import 'pressable.dart';

/// Снэкбар «профиль только для чтения» — единый для всех заблокированных рядов.
void showReadonlySnack(BuildContext context, [String? reason]) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(reason ?? 'Профиль только для чтения'),
        duration: const Duration(seconds: 2),
      ),
    );
}

/// A sheet may outlive the profile from which it was opened.
Future<bool> saveProfileSettings(
  BuildContext context,
  WidgetRef ref,
  String? profileId,
  AppSettings Function(AppSettings current) edit,
) async {
  if (!context.mounted) return false;
  final active = ref.read(profileProvider).asData?.value;
  final current = ref.read(settingsProvider).asData?.value;
  if (active == null ||
      active.activeProfileId != profileId ||
      current == null) {
    showReadonlySnack(context, 'Профиль изменился. Повторите действие.');
    return false;
  }
  if (active.isReadonly) {
    showReadonlySnack(context);
    return false;
  }
  try {
    final saved = await ref
        .read(settingsProvider.notifier)
        .save(edit(current), expectedProfileId: profileId);
    if (saved) return true;
  } catch (_) {
    // Do not expose storage errors or credentials in the UI.
  }
  if (context.mounted) {
    showReadonlySnack(
      context,
      'Не удалось сохранить настройки. Повторите попытку.',
    );
  }
  return false;
}

class ReadonlyProfileNotice extends StatelessWidget {
  const ReadonlyProfileNotice({super.key});

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).extension<TeapodTokens>()!;
    return Container(
      color: t.accentFade,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: Row(
        children: [
          Icon(Icons.lock_outline, color: t.textDim, size: 18),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'Профиль только для чтения. Для изменений выберите другой профиль в настройках.',
              style: AppTheme.sans(size: 14, color: t.text),
            ),
          ),
        ],
      ),
    );
  }
}

// ── Row: toggle ───────────────────────────────────────────────────

class SetRowToggle extends StatelessWidget {
  final TeapodTokens t;
  final String title;
  final String? hint;
  final String? lockedReason;
  final bool value;
  final bool locked;
  final void Function(bool) onChange;

  const SetRowToggle({
    super.key,
    required this.t,
    required this.title,
    required this.value,
    required this.onChange,
    this.locked = false,
    this.hint,
    this.lockedReason,
  });

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: title,
      hint: locked ? lockedReason ?? 'Профиль только для чтения' : hint,
      toggled: value,
      enabled: !locked,
      onTap: locked ? null : () => onChange(!value),
      excludeSemantics: true,
      child: Pressable(
        onTap: locked
            ? () => showReadonlySnack(context, lockedReason)
            : () => onChange(!value),
        child: Container(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 14),
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: t.lineSoft)),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: AppTheme.sans(size: 14, color: t.text)),
                    if (hint != null) ...[
                      const SizedBox(height: 3),
                      Text(
                        hint!,
                        style: AppTheme.mono(
                          size: 10,
                          color: t.textMuted,
                          letterSpacing: 0.5,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 14),
              SetSquareSwitch(t: t, value: value, onChanged: null),
            ],
          ),
        ),
      ),
    );
  }
}

// ── Square switch ─────────────────────────────────────────────────

class SetSquareSwitch extends StatelessWidget {
  final TeapodTokens t;
  final bool value;
  final void Function(bool)? onChanged;

  const SetSquareSwitch({
    super.key,
    required this.t,
    required this.value,
    this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Semantics(
      toggled: value,
      enabled: onChanged != null,
      child: Pressable(
        onTap: onChanged != null ? () => onChanged!(!value) : null,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          width: 44,
          height: 22,
          padding: const EdgeInsets.all(2),
          decoration: BoxDecoration(
            border: Border.all(color: value ? t.accent : t.line),
            color: value ? t.accentSoft : Colors.transparent,
          ),
          child: Align(
            alignment: value ? Alignment.centerRight : Alignment.centerLeft,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 150),
              width: 14,
              height: 14,
              color: value ? t.accent : t.textMuted,
            ),
          ),
        ),
      ),
    );
  }
}

// ── Row: chevron ──────────────────────────────────────────────────

class SetRowChev extends StatelessWidget {
  final TeapodTokens t;
  final String title;
  final String? hint;
  final bool locked;
  final bool last;
  final VoidCallback? onTap;

  const SetRowChev({
    super.key,
    required this.t,
    required this.title,
    this.locked = false,
    this.hint,
    this.last = false,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Pressable(
      onTap: locked ? () => showReadonlySnack(context) : onTap,
      child: Container(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 14),
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: last ? t.line : t.lineSoft)),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: AppTheme.sans(size: 14, color: t.text)),
                  if (hint != null) ...[
                    const SizedBox(height: 3),
                    Text(
                      hint!,
                      style: AppTheme.mono(
                        size: 10,
                        color: t.textMuted,
                        letterSpacing: 0.5,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 8),
            Text('›', style: AppTheme.mono(size: 16, color: t.textMuted)),
          ],
        ),
      ),
    );
  }
}

// ── Row: inline field ─────────────────────────────────────────────

class SetInlineField extends StatelessWidget {
  final TeapodTokens t;
  final String label;
  final Widget child;
  final bool locked;
  const SetInlineField({
    super.key,
    required this.t,
    required this.label,
    required this.child,
    this.locked = false,
  });

  @override
  Widget build(BuildContext context) {
    final row = Container(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: t.lineSoft)),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final labelWidget = Text(
            label,
            style: AppTheme.sans(size: 14, color: t.text),
          );
          if (constraints.maxWidth < 360 ||
              MediaQuery.textScalerOf(context).scale(14) > 18) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [labelWidget, const SizedBox(height: 10), child],
            );
          }
          return Row(
            children: [
              Expanded(child: labelWidget),
              const SizedBox(width: 12),
              child,
            ],
          );
        },
      ),
    );
    if (!locked) return row;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => showReadonlySnack(context),
      child: row,
    );
  }
}

// ── Cred text field ───────────────────────────────────────────────

class SetCredField extends StatelessWidget {
  final TextEditingController controller;
  final bool enabled;
  final String hint;
  final bool obscureText;
  final void Function(String) onChanged;
  final TeapodTokens t;

  const SetCredField({
    super.key,
    required this.controller,
    required this.enabled,
    required this.hint,
    required this.onChanged,
    required this.t,
    this.obscureText = false,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 140,
      child: TextField(
        controller: controller,
        enabled: enabled,
        obscureText: obscureText,
        textAlign: TextAlign.end,
        onChanged: onChanged,
        onEditingComplete: () => FocusScope.of(context).unfocus(),
        style: AppTheme.mono(size: 12, color: t.text),
        decoration: InputDecoration(
          hintText: hint,
          hintStyle: AppTheme.mono(size: 11, color: t.textMuted),
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 8,
            vertical: 6,
          ),
          isDense: true,
          enabledBorder: OutlineInputBorder(
            borderSide: BorderSide(color: t.line),
            borderRadius: BorderRadius.zero,
          ),
          focusedBorder: OutlineInputBorder(
            borderSide: BorderSide(color: t.accent),
            borderRadius: BorderRadius.zero,
          ),
          disabledBorder: OutlineInputBorder(
            borderSide: BorderSide(color: t.lineSoft),
            borderRadius: BorderRadius.zero,
          ),
        ),
      ),
    );
  }
}

// ── Compact numeric text field (порт, MTU, интервалы) ────────────

class SetNumField extends StatefulWidget {
  final TeapodTokens t;
  final int value;
  final int minimum;
  final int maximum;
  final bool enabled;
  final Future<bool> Function(int value) onSave;

  const SetNumField({
    super.key,
    required this.t,
    required this.value,
    required this.minimum,
    required this.maximum,
    required this.enabled,
    required this.onSave,
  });

  @override
  State<SetNumField> createState() => _SetNumFieldState();
}

class _SetNumFieldState extends State<SetNumField> {
  late final _controller = TextEditingController(text: widget.value.toString());
  late final _focus = FocusNode()..addListener(_focusChanged);
  bool _edited = false;
  bool _saving = false;
  String? _error;

  @override
  void didUpdateWidget(SetNumField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if ((oldWidget.enabled && !widget.enabled) ||
        (!_edited && widget.value != oldWidget.value)) {
      _controller.text = widget.value.toString();
      _edited = false;
      _error = null;
    }
  }

  void _focusChanged() {
    if (!_focus.hasFocus) _finish();
  }

  Future<void> _finish() async {
    if (!_edited || !mounted || !widget.enabled || _saving) return;
    _edited = false;
    final number = int.tryParse(_controller.text);
    if (number == null || number < widget.minimum || number > widget.maximum) {
      _controller.text = widget.value.toString();
      setState(
        () => _error =
            'Не сохранено. Введите ${widget.minimum}–${widget.maximum}',
      );
      return;
    }
    _controller.text = number.toString();
    if (number == widget.value) return;
    setState(() => _saving = true);
    final saved = await widget.onSave(number);
    if (!mounted) return;
    setState(() {
      _saving = false;
      if (!saved) {
        _controller.text = widget.value.toString();
        _error = 'Не удалось сохранить';
      }
    });
  }

  @override
  void dispose() {
    _focus.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.t;
    return SizedBox(
      width: 186,
      child: TextField(
        controller: _controller,
        focusNode: _focus,
        enabled: widget.enabled && !_saving,
        textAlign: TextAlign.center,
        keyboardType: TextInputType.number,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        onChanged: (_) {
          _edited = true;
          if (_error != null) setState(() => _error = null);
        },
        onTapOutside: (_) => _focus.unfocus(),
        onEditingComplete: _focus.unfocus,
        style: AppTheme.mono(size: 13, color: t.text),
        decoration: InputDecoration(
          errorText: _error,
          errorMaxLines: 5,
          errorStyle: AppTheme.sans(size: 12, color: t.dangerText),
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 8,
            vertical: 10,
          ),
          isDense: true,
          enabledBorder: OutlineInputBorder(
            borderSide: BorderSide(color: t.line),
            borderRadius: BorderRadius.zero,
          ),
          focusedBorder: OutlineInputBorder(
            borderSide: BorderSide(color: t.accent),
            borderRadius: BorderRadius.zero,
          ),
          disabledBorder: OutlineInputBorder(
            borderSide: BorderSide(color: t.lineSoft),
            borderRadius: BorderRadius.zero,
          ),
        ),
      ),
    );
  }
}

// ── Segmented square selector ─────────────────────────────────────

class SetSegSquare extends StatelessWidget {
  final TeapodTokens t;
  final String value;
  final List<(String, String)> opts;
  final bool locked;
  final void Function(String) onChanged;

  const SetSegSquare({
    super.key,
    required this.t,
    required this.value,
    required this.opts,
    required this.onChanged,
    this.locked = false,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(border: Border.all(color: t.line)),
      child: Wrap(
        children: opts.asMap().entries.map((e) {
          final idx = e.key;
          final (val, lab) = e.value;
          final active = value == val;
          return Semantics(
            button: true,
            selected: active,
            enabled: !locked,
            label: lab,
            excludeSemantics: true,
            onTap: locked ? null : () => onChanged(val),
            child: Pressable(
              onTap: locked
                  ? () => showReadonlySnack(context)
                  : () => onChanged(val),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: active ? t.accentSoft : Colors.transparent,
                  border: Border(
                    right: idx < opts.length - 1
                        ? BorderSide(color: t.line)
                        : BorderSide.none,
                  ),
                ),
                child: Text(
                  lab,
                  style: AppTheme.mono(
                    size: 11,
                    color: active ? t.accentText : t.textDim,
                    letterSpacing: 0.5,
                  ),
                ),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }
}

class SetSectionHeader extends StatelessWidget {
  final TeapodTokens t;
  final String addr;
  final String label;
  const SetSectionHeader({
    super.key,
    required this.t,
    required this.addr,
    required this.label,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: t.lineSoft)),
      ),
      child: Row(
        children: [
          Text(
            addr,
            style: AppTheme.mono(
              size: 10,
              color: t.textMuted,
              letterSpacing: 1,
            ),
          ),
          const SizedBox(width: 8),
          Text('·', style: AppTheme.mono(size: 10, color: t.textMuted)),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              label.toUpperCase(),
              style: AppTheme.mono(
                size: 10,
                color: t.textDim,
                letterSpacing: 1,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class SetCornerTicks extends StatelessWidget {
  final TeapodTokens t;
  final Color color;
  const SetCornerTicks({super.key, required this.t, required this.color});

  @override
  Widget build(BuildContext context) {
    return Positioned.fill(
      child: IgnorePointer(
        child: Stack(
          children: [
            Positioned(
              top: 6,
              left: 6,
              child: _SmallTick(color: color, tl: true),
            ),
            Positioned(
              top: 6,
              right: 6,
              child: _SmallTick(color: color, tr: true),
            ),
            Positioned(
              bottom: 6,
              left: 6,
              child: _SmallTick(color: color, bl: true),
            ),
            Positioned(
              bottom: 6,
              right: 6,
              child: _SmallTick(color: color, br: true),
            ),
          ],
        ),
      ),
    );
  }
}

class _SmallTick extends StatelessWidget {
  final Color color;
  final bool tl, tr, bl, br;
  const _SmallTick({
    required this.color,
    this.tl = false,
    this.tr = false,
    this.bl = false,
    this.br = false,
  });

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: const Size(8, 8),
    painter: _SmallTickPainter(color: color, tl: tl, tr: tr, bl: bl, br: br),
  );
}

class _SmallTickPainter extends CustomPainter {
  final Color color;
  final bool tl, tr, bl, br;
  const _SmallTickPainter({
    required this.color,
    required this.tl,
    required this.tr,
    required this.bl,
    required this.br,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = color
      ..strokeWidth = 1
      ..style = PaintingStyle.stroke;
    final w = size.width;
    final h = size.height;
    if (tl) {
      canvas.drawLine(Offset.zero, Offset(w, 0), p);
      canvas.drawLine(Offset.zero, Offset(0, h), p);
    }
    if (tr) {
      canvas.drawLine(Offset(0, 0), Offset(w, 0), p);
      canvas.drawLine(Offset(w, 0), Offset(w, h), p);
    }
    if (bl) {
      canvas.drawLine(Offset(0, h), Offset(w, h), p);
      canvas.drawLine(Offset(0, 0), Offset(0, h), p);
    }
    if (br) {
      canvas.drawLine(Offset(0, h), Offset(w, h), p);
      canvas.drawLine(Offset(w, 0), Offset(w, h), p);
    }
  }

  @override
  bool shouldRepaint(_SmallTickPainter old) => old.color != color;
}
