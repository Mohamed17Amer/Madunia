import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../l10n/l10n.dart';
import '../utils/calc.dart';
import '../utils/launch.dart';
import 'ui.dart';

/// Opens the calculator. With [pick] = true it returns the result
/// (used by amount fields: the "=" button puts the number in the field).
Future<double?> showCalculator(BuildContext context, {String initial = '', bool pick = false}) =>
    showAppSheet<double>(context, _Calculator(initial: initial, pick: pick));

class _Calculator extends StatefulWidget {
  final String initial;
  final bool pick;
  const _Calculator({required this.initial, required this.pick});

  @override
  State<_Calculator> createState() => _CalculatorState();
}

class _CalculatorState extends State<_Calculator> {
  late String _expr = widget.initial.trim();
  final List<String> _history = [];
  final _focus = FocusNode();

  double? get _value => Calc.eval(_expr);

  void _tap(String k) {
    setState(() {
      switch (k) {
        case 'C':
          _expr = '';
        case '⌫':
          if (_expr.isNotEmpty) _expr = _expr.substring(0, _expr.length - 1);
        case '=':
          final v = _value;
          if (v != null) {
            _history.insert(0, '$_expr = ${Calc.show(v)}');
            if (_history.length > 6) _history.removeLast();
            _expr = Calc.show(v);
          }
        default:
          _expr += k;
      }
    });
  }

  KeyEventResult _onKey(FocusNode n, KeyEvent e) {
    if (e is! KeyDownEvent) return KeyEventResult.ignored;
    final ch = e.character;
    if (e.logicalKey == LogicalKeyboardKey.backspace) {
      _tap('⌫');
    } else if (e.logicalKey == LogicalKeyboardKey.enter || e.logicalKey == LogicalKeyboardKey.numpadEnter || ch == '=') {
      if (widget.pick && _value != null) {
        Navigator.pop(context, _value);
      } else {
        _tap('=');
      }
    } else if (e.logicalKey == LogicalKeyboardKey.delete) {
      _tap('C');
    } else if (ch != null && RegExp(r'^[0-9.+\-*/%()×÷]$').hasMatch(ch)) {
      _tap(ch == '*' ? '×' : (ch == '/' ? '÷' : ch));
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final v = _value;
    const keys = [
      ['C', '(', ')', '÷'],
      ['7', '8', '9', '×'],
      ['4', '5', '6', '-'],
      ['1', '2', '3', '+'],
      ['%', '0', '.', '⌫'],
    ];
    return Focus(
      focusNode: _focus,
      autofocus: true,
      onKeyEvent: _onKey,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Icon(Icons.calculate_rounded),
                const Gap(8),
                Expanded(child: Text(context.t('calculator'), style: Theme.of(context).textTheme.titleLarge)),
                if (v != null)
                  IconButton(
                    tooltip: context.t('copy'),
                    icon: const Icon(Icons.copy_rounded),
                    onPressed: () async {
                      await Launch.copy(Calc.show(v));
                      if (context.mounted) showSnack(context, context.t('copied'));
                    },
                  ),
              ],
            ),
            for (final h in _history)
              Text(h, textDirection: TextDirection.ltr, textAlign: TextAlign.end, style: TextStyle(color: cs.outline)),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(color: cs.surfaceContainerHighest, borderRadius: BorderRadius.circular(16)),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    _expr.isEmpty ? '0' : _expr,
                    textDirection: TextDirection.ltr,
                    style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w600),
                  ),
                  Text(
                    v == null ? ' ' : '= ${Calc.show(v)}',
                    textDirection: TextDirection.ltr,
                    style: TextStyle(fontSize: 18, color: cs.primary, fontWeight: FontWeight.w700),
                  ),
                ],
              ),
            ),
            const Gap(10),
            for (final row in keys)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(
                  children: [
                    for (final k in row)
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 3),
                          child: SizedBox(
                            height: 52,
                            child: '0123456789.'.contains(k)
                                ? OutlinedButton(onPressed: () => _tap(k), child: Text(k, style: const TextStyle(fontSize: 20)))
                                : FilledButton.tonal(onPressed: () => _tap(k), child: Text(k, style: const TextStyle(fontSize: 20))),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            const Gap(4),
            Row(
              children: [
                Expanded(
                  child: FilledButton(
                    onPressed: () => _tap('='),
                    child: const Text('=', style: TextStyle(fontSize: 22)),
                  ),
                ),
                if (widget.pick) ...[
                  const Gap(8),
                  Expanded(
                    child: FilledButton.icon(
                      icon: const Icon(Icons.check_rounded),
                      label: Text(context.t('use_result')),
                      onPressed: v == null ? null : () => Navigator.pop(context, v),
                    ),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Full page version (from the menu / search / assistant).
class CalculatorPage extends StatelessWidget {
  const CalculatorPage({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(context.t('calculator'))),
    body: const SingleChildScrollView(
      padding: EdgeInsets.only(top: 12),
      child: Center(child: SizedBox(width: 440, child: _Calculator(initial: '', pick: false))),
    ),
  );
}
