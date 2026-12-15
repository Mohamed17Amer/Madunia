import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:speech_to_text/speech_to_text.dart';

import '../../core/l10n/l10n.dart';
import '../../core/models/apartment.dart';
import '../../core/models/app_user.dart';
import '../../core/models/bill_item.dart';
import '../../core/reminders/reminder_settings.dart';
import '../../core/router/nav.dart';
import '../../core/services/bills_repo.dart';
import '../../core/services/places_repo.dart';
import '../../core/session/session_cubit.dart';
import '../../core/utils/arabic.dart';
import '../../core/utils/calc.dart';
import '../../core/utils/dates.dart';
import '../../core/utils/money.dart';
import '../../core/widgets/calculator.dart';
import '../../core/widgets/ui.dart';
import '../location/ride_sheet.dart';
import '../search/search_page.dart';

class _Msg {
  final bool bot;
  final String text;
  final List<(String label, String route)> actions;
  const _Msg(this.bot, this.text, [this.actions = const []]);
}

/// The in-app assistant: answers simple questions from your own data
/// (what you owe, last bill, how to pay, rules...), opens pages, does math,
/// and understands voice commands. Works offline from the app's data — no
/// outside AI service.
class AssistantPage extends StatefulWidget {
  final bool voice;
  const AssistantPage({super.key, this.voice = false});

  @override
  State<AssistantPage> createState() => _AssistantPageState();
}

class _AssistantPageState extends State<AssistantPage> {
  final _ctrl = TextEditingController();
  final _scroll = ScrollController();
  final List<_Msg> _msgs = [];
  final _speech = SpeechToText();
  bool _speechReady = false;
  bool _listening = false;
  bool _busy = false;
  late final AppUser _me = context.read<SessionCubit>().state.user!;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      setState(() => _msgs.add(_Msg(true, context.tf('bot_hello', {'name': _me.displayName.split(' ').first}))));
      if (widget.voice) _listen();
    });
  }

  @override
  void dispose() {
    _speech.stop();
    _ctrl.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _listen() async {
    if (_listening) {
      await _speech.stop();
      setState(() => _listening = false);
      return;
    }
    if (!_speechReady) {
      _speechReady = await _speech.initialize(onError: (_) {
        if (mounted) setState(() => _listening = false);
      }, onStatus: (s) {
        if (mounted && (s == 'done' || s == 'notListening')) setState(() => _listening = false);
      });
    }
    if (!_speechReady) {
      if (mounted) showSnack(context, context.t('voice_unavailable'), error: true);
      return;
    }
    if (!mounted) return;
    setState(() => _listening = true);
    await _speech.listen(
      listenOptions: SpeechListenOptions(
        partialResults: true,
        localeId: context.isAr ? 'ar_EG' : 'en_US',
        listenFor: const Duration(seconds: 12),
        pauseFor: const Duration(seconds: 3),
      ),
      onResult: (r) {
        setState(() => _ctrl.text = r.recognizedWords);
        if (r.finalResult && r.recognizedWords.trim().isNotEmpty) {
          _send(voice: true);
        }
      },
    );
  }

  Future<void> _send({bool voice = false}) async {
    final q = _ctrl.text.trim();
    if (q.isEmpty || _busy) return;
    _ctrl.clear();
    setState(() {
      _msgs.add(_Msg(false, q));
      _busy = true;
    });
    _toEnd();
    final a = await _answer(q);
    if (!mounted) return;
    setState(() {
      _msgs.add(a);
      _busy = false;
    });
    _toEnd();
    // Voice command with exactly one page to open: go there directly.
    if (voice && a.actions.length == 1 && a.actions.first.$2.startsWith('/')) {
      await Future<void>.delayed(const Duration(milliseconds: 700));
      if (mounted) context.open(a.actions.first.$2);
    }
  }

  void _toEnd() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (_scroll.hasClients) _scroll.animateTo(_scroll.position.maxScrollExtent, duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
  });

  bool _has(String q, List<String> words) => words.any((w) => q.contains(Arabic.normalize(w)));

  Future<_Msg> _answer(String raw) async {
    final q = Arabic.normalize(raw.toLowerCase());
    final t = context.t;
    final tf = context.tf;
    final me = context.read<SessionCubit>().state.user ?? _me;
    final aptId = me.apartmentId;

    // math: "احسب 250*3" or a bare expression
    final expr = raw.replaceAll(RegExp(r'^(احسب|حسب|calc|calculate)\s*'), '');
    final v = Calc.eval(expr);
    if (v != null && RegExp(r'[+\-*/×÷%]').hasMatch(expr)) {
      return _Msg(true, '$expr = ${Calc.show(v)}', [(t('calculator'), 'calc:$expr')]);
    }
    if (_has(q, ['قسم', 'split', 'اقسم'])) {
      final nums = RegExp(r'\d+(\.\d+)?').allMatches(raw).map((m) => double.parse(m.group(0)!)).toList();
      if (nums.length >= 2 && nums[1] > 0) {
        final each = (nums[0] / nums[1]).floorToDouble();
        final rest = nums[0] - each * nums[1];
        return _Msg(true, tf('bot_split', {'total': Calc.show(nums[0]), 'n': Calc.show(nums[1]), 'each': Calc.show(each), 'rest': Calc.show(rest)}));
      }
    }
    if (_has(q, ['اوبر', 'uber', 'كريم', 'careem', 'عربيه', 'تاكسي', 'ride', 'taxi'])) {
      return _Msg(true, t('bot_ride'), [(t('ride_title'), 'ride:')]);
    }
    if (_has(q, ['نجده', 'الحقوني', 'الحقني', 'sos', 'help me', 'طوارئ'])) {
      return _Msg(true, t('bot_sos'), [(t('my_location'), '/location')]);
    }
    if (_has(q, ['صلاه', 'الصلاه', 'اذان', 'الفجر', 'الظهر', 'العصر', 'المغرب', 'العشاء', 'prayer'])) {
      final s = await ReminderStore.load();
      final times = s.calculator.forDay(DateTime.now());
      String hm(DateTime d) => '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
      return _Msg(true, [for (final e in times.entries) '${t('prayer_${e.key.name}')}: ${hm(e.value.add(Duration(minutes: s.offsets[e.key] ?? 0)))}'].join('\n'), [(t('reminders'), '/reminders')]);
    }
    if (_has(q, ['اهلا', 'السلام', 'هاي', 'صباح', 'مساء', 'hello', 'hi'])) {
      return _Msg(true, t('bot_greet'));
    }
    if (_has(q, ['عليا', 'عليه', 'مطلوب', 'حسابي', 'كام', 'balance', 'owe', 'مديونيه', 'مديونية'])) {
      final due = me.netDue;
      return _Msg(
        true,
        due > 0.009 ? tf('bot_owe', {'amount': Money.format(due)}) : (due < -0.009 ? tf('bot_credit', {'amount': Money.format(-due)}) : t('bot_clear')),
        [if (aptId != null) (t('my_bill'), '/apt/$aptId/resident/${me.id}')],
      );
    }
    if (_has(q, ['اخر فاتوره', 'اخر بند', 'last bill', 'اخر حاجه'])) {
      final items = await const BillsRepo().fetch(me.id).catchError((_) => <BillItem>[]);
      if (items.isEmpty) return _Msg(true, t('bot_no_bills'));
      items.sort((a, b) => b.sortDate.compareTo(a.sortDate));
      final i = items.first;
      return _Msg(true, tf('bot_last_bill', {'name': i.recordName, 'amount': Money.format(i.recordMoneyValue), 'date': Dates.day(i.sortDate)}),
          [if (aptId != null) (t('my_bill'), '/apt/$aptId/resident/${me.id}')]);
    }
    Apartment? apt;
    if (aptId != null) apt = await const PlacesRepo().getApartment(aptId).catchError((_) => null);
    if (_has(q, ['ادفع', 'دفع', 'انستاباي', 'محفظه', 'تحويل', 'pay', 'instapay'])) {
      final p = apt?.payment;
      final lines = [
        if (p?.hasInstapay ?? false) 'InstaPay: ${p!.instapayHandle} ${p.instapayLink}',
        if (p?.hasWallet ?? false) '${p!.walletName.isEmpty ? t('wallet') : p.walletName}: ${p.walletNumber}',
        if ((p?.cashNote ?? '').isNotEmpty) '${t('cash')}: ${p!.cashNote}',
      ];
      return _Msg(true, '${t('bot_pay')}\n${lines.join('\n')}', [if (aptId != null) (t('my_bill'), '/apt/$aptId/resident/${me.id}')]);
    }
    if (_has(q, ['سند', 'سندات', 'receipt voucher'])) {
      return _Msg(true, t('bot_receipts_explain'), [if (aptId != null) (t('receipts'), '/apt/$aptId/receipts')]);
    }
    if (_has(q, ['قواعد', 'قوانين', 'rules'])) {
      final rules = (apt?.rules.isNotEmpty ?? false) ? apt!.rules : Apartment.defaultRules;
      return _Msg(true, rules.map((r) => '• $r').join('\n'), [if (aptId != null) (t('rules'), '/apt/$aptId/rules')]);
    }
    if (_has(q, ['مين المدير', 'المدير', 'manager'])) {
      return _Msg(true, apt?.managerId == null ? t('bot_no_manager') : t('bot_manager_chat'), [(t('chats'), '/chats')]);
    }
    if (_has(q, ['دور', 'ابحث', 'بحث', 'search', 'find'])) {
      final term = raw.replaceAll(RegExp(r'^(دور|دوّر|ابحث|بحث|search|find)\s*(على|عن)?\s*'), '');
      return _Msg(true, tf('bot_search', {'q': term}), [(t('search'), '/search?q=${Uri.encodeComponent(term)}')]);
    }
    if (_has(q, ['ساعدني', 'مساعده', 'تعمل ايه', 'help', 'اوامر'])) {
      return _Msg(true, t('bot_help'), [(t('guide'), '/guide')]);
    }
    // "افتح ..." or any page name
    final pages = appPages(me);
    final matches = pages.where((p) => _has(q, [...p.$4, t(p.$1)])).toList();
    if (matches.isNotEmpty) {
      return _Msg(true, t('bot_open'), [for (final p in matches.take(4)) (t(p.$1), p.$3)]);
    }
    return _Msg(true, t('bot_unknown'), [(t('search'), '/search?q=${Uri.encodeComponent(raw)}'), (t('guide'), '/guide')]);
  }

  Future<void> _action(String route) async {
    if (route == 'ride:') {
      await showRideSheet(context);
      return;
    }
    if (route.startsWith('calc:')) {
      await showCalculator(context, initial: route.substring(5));
      return;
    }
    context.open(route);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final chips = [context.t('bot_q1'), context.t('bot_q2'), context.t('bot_q3'), context.t('bot_q4'), context.t('bot_q5')];
    return Scaffold(
      appBar: AppBar(title: Text(context.t('assistant'))),
      body: Column(
        children: [
          Expanded(
            child: ListView.builder(
              controller: _scroll,
              padding: const EdgeInsets.all(12),
              itemCount: _msgs.length + (_busy ? 1 : 0),
              itemBuilder: (context, i) {
                if (i >= _msgs.length) return const Padding(padding: EdgeInsets.all(8), child: LinearProgressIndicator());
                final m = _msgs[i];
                return Align(
                  alignment: m.bot ? AlignmentDirectional.centerStart : AlignmentDirectional.centerEnd,
                  child: Container(
                    margin: const EdgeInsets.symmetric(vertical: 4),
                    padding: const EdgeInsets.all(12),
                    constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * 0.82),
                    decoration: BoxDecoration(
                      color: m.bot ? cs.surfaceContainerHighest : cs.primaryContainer,
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (m.bot) Row(children: [Icon(Icons.smart_toy_rounded, size: 16, color: cs.primary), const Gap(4), Text(context.t('assistant'), style: TextStyle(fontSize: 11, color: cs.primary))]),
                        SelectableText(m.text),
                        if (m.actions.isNotEmpty) ...[
                          const Gap(6),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: [for (final a in m.actions) ActionChip(label: Text(a.$1), onPressed: () => _action(a.$2))],
                          ),
                        ],
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
          SizedBox(
            height: 44,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 8),
              children: [
                for (final c in chips)
                  Padding(
                    padding: const EdgeInsetsDirectional.only(end: 6),
                    child: ActionChip(
                      label: Text(c),
                      onPressed: () {
                        _ctrl.text = c;
                        _send();
                      },
                    ),
                  ),
              ],
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
              child: Row(
                children: [
                  IconButton.filledTonal(
                    tooltip: context.t('voice_command'),
                    icon: Icon(_listening ? Icons.stop_rounded : Icons.mic_rounded, color: _listening ? cs.error : null),
                    onPressed: _listen,
                  ),
                  const Gap(6),
                  Expanded(
                    child: TextField(
                      controller: _ctrl,
                      textInputAction: TextInputAction.send,
                      onSubmitted: (_) => _send(),
                      decoration: InputDecoration(
                        hintText: _listening ? context.t('listening') : context.t('bot_type'),
                        isDense: true,
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(24)),
                      ),
                    ),
                  ),
                  const Gap(6),
                  IconButton.filled(icon: const Icon(Icons.send_rounded), onPressed: _send),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
