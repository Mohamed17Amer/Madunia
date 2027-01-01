import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../l10n/l10n.dart';
import '../services/user_photos.dart';
import '../session/settings_cubit.dart';
import '../theme/app_theme.dart';
import '../utils/calc.dart';
import '../utils/money.dart';
import 'calculator.dart';

/// Max width for content on tablets / web, so lines don't stretch.
class Constrained extends StatelessWidget {
  final Widget child;
  final double maxWidth;
  const Constrained({super.key, required this.child, this.maxWidth = 860});

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.topCenter,
    child: ConstrainedBox(
      constraints: BoxConstraints(maxWidth: maxWidth),
      child: child,
    ),
  );
}

class Gap extends StatelessWidget {
  final double size;
  const Gap(this.size, {super.key});
  @override
  Widget build(BuildContext context) => SizedBox(width: size, height: size);
}

class SectionTitle extends StatelessWidget {
  final String text;
  final Widget? trailing;
  const SectionTitle(this.text, {super.key, this.trailing});

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsetsDirectional.fromSTEB(4, 18, 4, 8),
    child: Row(
      children: [
        Expanded(
          child: Text(
            text,
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        ?trailing,
      ],
    ),
  );
}

class EmptyState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? message;
  final Widget? action;
  const EmptyState({
    super.key,
    required this.icon,
    required this.title,
    this.message,
    this.action,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 76,
              height: 76,
              decoration: BoxDecoration(
                color: cs.primaryContainer.withValues(alpha: 0.6),
                shape: BoxShape.circle,
              ),
              child: Icon(icon, size: 36, color: cs.onPrimaryContainer),
            ),
            const Gap(16),
            Text(
              title,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            if (message != null) ...[
              const Gap(6),
              Text(
                message!,
                textAlign: TextAlign.center,
                style: TextStyle(color: cs.onSurfaceVariant),
              ),
            ],
            if (action != null) ...[const Gap(16), action!],
          ],
        ),
      ),
    );
  }
}

class LoadingView extends StatelessWidget {
  const LoadingView({super.key});
  @override
  Widget build(BuildContext context) =>
      const Center(child: Padding(padding: EdgeInsets.all(32), child: CircularProgressIndicator()));
}

class ErrorView extends StatelessWidget {
  final Object? error;
  const ErrorView(this.error, {super.key});
  @override
  Widget build(BuildContext context) => EmptyState(
    icon: Icons.cloud_off_rounded,
    title: context.t('err_load'),
    message: context.t('err_load_hint'),
  );
}

/// StreamBuilder with loading / error / data states.
class StreamView<T> extends StatelessWidget {
  final Stream<T> stream;
  final Widget Function(BuildContext, T) builder;
  final T? initialData;
  const StreamView({
    super.key,
    required this.stream,
    required this.builder,
    this.initialData,
  });

  @override
  Widget build(BuildContext context) => StreamBuilder<T>(
    stream: stream,
    initialData: initialData,
    builder: (context, snap) {
      if (snap.hasError) return ErrorView(snap.error);
      final data = snap.data;
      if (data == null) return const LoadingView();
      return builder(context, data);
    },
  );
}

/// Amount with sign colouring.
class MoneyText extends StatelessWidget {
  final num value;
  final TextStyle? style;
  final bool colored;
  const MoneyText(this.value, {super.key, this.style, this.colored = false});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    Color? color;
    if (colored) {
      color = value > 0.009
          ? cs.error
          : (value < -0.009 ? const Color(0xFF2E7D6B) : cs.onSurfaceVariant);
    }
    return Text(
      Money.format(value),
      textDirection: TextDirection.ltr,
      style: (style ?? const TextStyle()).copyWith(
        color: color ?? style?.color,
        fontWeight: style?.fontWeight ?? FontWeight.w700,
      ),
    );
  }
}

class StatTile extends StatelessWidget {
  final String label;
  final String value;
  final IconData icon;
  final Color? color;
  final VoidCallback? onTap;
  const StatTile({
    super.key,
    required this.label,
    required this.value,
    required this.icon,
    this.color,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final c = color ?? cs.primary;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: c.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(icon, color: c, size: 20),
              ),
              const Gap(10),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: AlignmentDirectional.centerStart,
                child: Text(
                  value,
                  textDirection: TextDirection.ltr,
                  style: Theme.of(context).textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: cs.onSurfaceVariant, fontSize: 12.5),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Responsive grid of stat tiles (2 on phones, up to 4 on wide screens).
class StatGrid extends StatelessWidget {
  final List<Widget> children;
  const StatGrid({super.key, required this.children});

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, c) {
      final cols = c.maxWidth > 760 ? 4 : (c.maxWidth > 480 ? 3 : 2);
      const spacing = 10.0;
      final w = (c.maxWidth - spacing * (cols - 1)) / cols;
      return Wrap(
        spacing: spacing,
        runSpacing: spacing,
        children: children.map((e) => SizedBox(width: w, child: e)).toList(),
      );
    },
  );
}

class Pill extends StatelessWidget {
  final String text;
  final Color color;
  final IconData? icon;
  const Pill(this.text, {super.key, required this.color, this.icon});

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
    decoration: BoxDecoration(
      color: color.withValues(alpha: 0.13),
      borderRadius: BorderRadius.circular(20),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (icon != null) ...[Icon(icon, size: 13, color: color), const Gap(4)],
        Text(
          text,
          style: TextStyle(color: color, fontSize: 11.5, fontWeight: FontWeight.w700),
        ),
      ],
    ),
  );
}

class Avatar extends StatelessWidget {
  final String text;
  final int? color;
  final double size;
  /// With both set, shows the person's profile photo (falls back to the letter).
  final String? userId;
  final int? photoRev;
  /// A photo already in memory (e.g. while editing).
  final Uint8List? bytes;
  const Avatar({super.key, required this.text, this.color, this.size = 42, this.userId, this.photoRev, this.bytes});

  Widget _letter() {
    final c = color != null ? Color(color!) : ItemPalette.forKey(text);
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: c, shape: BoxShape.circle),
      child: Text(
        text,
        style: TextStyle(
          color: Colors.white,
          fontWeight: FontWeight.w700,
          fontSize: size * 0.38,
        ),
      ),
    );
  }

  Widget _img(Uint8List b) => ClipOval(
        child: Image.memory(b, width: size, height: size, fit: BoxFit.cover, gaplessPlayback: true,
            errorBuilder: (_, _, _) => _letter()),
      );

  @override
  Widget build(BuildContext context) {
    if (bytes != null) return _img(bytes!);
    if (userId == null || photoRev == null) return _letter();
    return FutureBuilder<Uint8List?>(
      future: UserPhotos.get(userId!, photoRev!),
      builder: (context, snap) => snap.data == null ? _letter() : _img(snap.data!),
    );
  }
}

/// Red banner above form buttons (instead of a SnackBar covering them).
class FormErrorBanner extends StatelessWidget {
  final String? message;
  const FormErrorBanner(this.message, {super.key});

  @override
  Widget build(BuildContext context) {
    if (message == null) return const SizedBox.shrink();
    final cs = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: cs.errorContainer,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Icon(Icons.error_outline_rounded, color: cs.onErrorContainer),
          const Gap(8),
          Expanded(
            child: Text(message!, style: TextStyle(color: cs.onErrorContainer)),
          ),
        ],
      ),
    );
  }
}

/// Amount input that accepts Arabic digits.
class AmountField extends StatelessWidget {
  final TextEditingController controller;
  final String label;
  final bool allowZero;
  final ValueChanged<String>? onChanged;
  const AmountField({
    super.key,
    required this.controller,
    required this.label,
    this.allowZero = false,
    this.onChanged,
  });

  @override
  Widget build(BuildContext context) => TextFormField(
    controller: controller,
    keyboardType: const TextInputType.numberWithOptions(decimal: true),
    textDirection: TextDirection.ltr,
    onChanged: onChanged,
    decoration: InputDecoration(
      labelText: label,
      suffixText: 'ج.م',
      prefixIcon: const Icon(Icons.payments_outlined),
      suffixIcon: IconButton(
        tooltip: context.t('calculator'),
        icon: const Icon(Icons.calculate_outlined),
        onPressed: () async {
          final v = await showCalculator(context, initial: controller.text, pick: true);
          if (v == null) return;
          controller.text = Calc.show(v);
          onChanged?.call(controller.text);
        },
      ),
    ),
    validator: (v) {
      final n = Money.parse(v);
      if (n == null) return context.t('v_amount');
      if (n < 0 || (!allowZero && n == 0)) return context.t('v_amount');
      return null;
    },
  );
}

/// Colour that slowly moves through [ItemPalette] when rotation is on.
class RotatingColor extends StatefulWidget {
  final Color base;
  final int offset;
  final Widget Function(BuildContext, Color) builder;
  const RotatingColor({
    super.key,
    required this.base,
    required this.offset,
    required this.builder,
  });

  @override
  State<RotatingColor> createState() => _RotatingColorState();
}

class _RotatingColorState extends State<RotatingColor> {
  Timer? _timer;
  int _tick = 0;
  int _seconds = 0;

  void _setup(int seconds) {
    if (seconds == _seconds) return;
    _seconds = seconds;
    _timer?.cancel();
    if (seconds > 0) {
      _timer = Timer.periodic(Duration(seconds: seconds), (_) {
        if (mounted) setState(() => _tick++);
      });
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final seconds = context.select((SettingsCubit c) => c.state.rotateSeconds);
    _setup(seconds);
    Color target = widget.base;
    if (seconds > 0) {
      final start = ItemPalette.colors.indexWhere(
        (c) => c.toARGB32() == widget.base.toARGB32(),
      );
      target = ItemPalette.byIndex((start < 0 ? widget.offset : start) + _tick);
    }
    return TweenAnimationBuilder<Color?>(
      tween: ColorTween(end: target),
      duration: const Duration(milliseconds: 900),
      curve: Curves.easeInOut,
      builder: (context, c, _) => widget.builder(context, c ?? target),
    );
  }
}

// ---------------------------------------------------------------------------
// dialogs & feedback

void showSnack(BuildContext context, String message, {bool error = false}) {
  final cs = Theme.of(context).colorScheme;
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: error ? cs.error : null,
      ),
    );
}

Future<bool> confirm(
  BuildContext context, {
  required String title,
  String? message,
  String? okText,
  bool danger = false,
}) async {
  final cs = Theme.of(context).colorScheme;
  final r = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(title),
      content: message == null ? null : Text(message),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(c, false),
          child: Text(context.t('cancel')),
        ),
        FilledButton(
          // focused, so Enter = OK and Escape = cancel
          autofocus: true,
          style: danger ? FilledButton.styleFrom(backgroundColor: cs.error) : null,
          onPressed: () => Navigator.pop(c, true),
          child: Text(okText ?? context.t('ok')),
        ),
      ],
    ),
  );
  return r ?? false;
}

/// Ask for one line of text.
Future<String?> promptText(
  BuildContext context, {
  required String title,
  String? label,
  String initial = '',
  int maxLines = 1,
}) async {
  final ctrl = TextEditingController(text: initial);
  final r = await showDialog<String>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(title),
      content: TextField(
        controller: ctrl,
        autofocus: true,
        maxLines: maxLines,
        textInputAction: maxLines == 1 ? TextInputAction.done : TextInputAction.newline,
        // Enter = save (single-line); Escape closes the dialog.
        onSubmitted: maxLines == 1 ? (_) => Navigator.pop(c, ctrl.text.trim()) : null,
        decoration: InputDecoration(labelText: label),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(c),
          child: Text(context.t('cancel')),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(c, ctrl.text.trim()),
          child: Text(context.t('save')),
        ),
      ],
    ),
  );
  ctrl.dispose();
  return r;
}

/// Bottom sheet that grows with the keyboard.
/// [scroll]: for forms — the sheet scrolls when it is taller than the
/// screen (small phones, keyboard open, many people to pick from).
Future<T?> showAppSheet<T>(BuildContext context, Widget child, {bool scroll = false}) {
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (c) => Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(c).bottom),
      child: Constrained(maxWidth: 640, child: scroll ? SingleChildScrollView(child: child) : child),
    ),
  );
}

/// Pick a colour from [ItemPalette]. Returns -1 for "no colour".
Future<int?> pickItemColor(BuildContext context, {int? current}) {
  return showAppSheet<int>(
    context,
    Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(context.t('pick_color'), style: Theme.of(context).textTheme.titleMedium),
          const Gap(16),
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              for (final c in ItemPalette.colors)
                InkWell(
                  borderRadius: BorderRadius.circular(30),
                  onTap: () => Navigator.pop(context, c.toARGB32()),
                  child: Container(
                    width: 46,
                    height: 46,
                    decoration: BoxDecoration(
                      color: c,
                      shape: BoxShape.circle,
                      border: current == c.toARGB32()
                          ? Border.all(
                              color: Theme.of(context).colorScheme.onSurface,
                              width: 3,
                            )
                          : null,
                    ),
                  ),
                ),
              InkWell(
                borderRadius: BorderRadius.circular(30),
                onTap: () => Navigator.pop(context, -1),
                child: Container(
                  width: 46,
                  height: 46,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(color: Theme.of(context).colorScheme.outline),
                  ),
                  child: const Icon(Icons.format_color_reset_rounded),
                ),
              ),
            ],
          ),
        ],
      ),
    ),
  );
}

/// Segmented choice using chips (RadioListTile.groupValue is deprecated).
class ChoiceRow<T> extends StatelessWidget {
  final List<T> values;
  final T selected;
  final String Function(T) label;
  final IconData Function(T)? icon;
  final ValueChanged<T> onChanged;
  const ChoiceRow({
    super.key,
    required this.values,
    required this.selected,
    required this.label,
    required this.onChanged,
    this.icon,
  });

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 8,
    runSpacing: 8,
    children: [
      for (final v in values)
        ChoiceChip(
          selected: v == selected,
          avatar: icon == null ? null : Icon(icon!(v), size: 18),
          label: Text(label(v)),
          onSelected: (_) => onChanged(v),
        ),
    ],
  );
}
