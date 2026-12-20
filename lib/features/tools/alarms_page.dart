import 'package:flutter/material.dart';

import '../../core/l10n/l10n.dart';
import '../../core/notify/local_notifier.dart';
import '../../core/reminders/reminder_scheduler.dart';
import '../../core/reminders/reminder_settings.dart';
import '../../core/reminders/reminder_texts.dart';
import '../../core/utils/dates.dart';
import '../../core/widgets/ui.dart';

/// Simple alarm clock (rings with the alarm sound, even with the app closed).
class AlarmsPage extends StatefulWidget {
  const AlarmsPage({super.key});

  @override
  State<AlarmsPage> createState() => _AlarmsPageState();
}

class _AlarmsPageState extends State<AlarmsPage> {
  ReminderSettings? _s;

  @override
  void initState() {
    super.initState();
    ReminderStore.load().then((s) => mounted ? setState(() => _s = s) : null);
  }

  Future<void> _save(List<Alarm> alarms) async {
    final s = _s!.copyWith(alarms: alarms);
    setState(() => _s = s);
    await ReminderStore.save(s);
    await LocalNotifier.instance.requestPermission();
    if (mounted) await ReminderScheduler.scheduleAlarms(s, reminderTexts(context));
  }

  Future<void> _edit({Alarm? a, int? index}) async {
    final t = await showTimePicker(context: context, initialTime: TimeOfDay(hour: a?.hour ?? 7, minute: a?.minute ?? 0));
    if (t == null || !mounted) return;
    final label = TextEditingController(text: a?.label ?? '');
    final days = <int>{...?a?.days};
    final ok = await showAppSheet<bool>(
      context,
      StatefulBuilder(
        builder: (context, set) => Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(t.format(context), textAlign: TextAlign.center, style: Theme.of(context).textTheme.displaySmall),
              const Gap(8),
              TextField(controller: label, autofocus: true, decoration: InputDecoration(labelText: context.t('alarm_label'))),
              const Gap(10),
              Text(context.t('alarm_repeat')),
              Wrap(
                spacing: 4,
                children: [
                  for (var d = 1; d <= 7; d++)
                    FilterChip(
                      label: Text(Dates.weekdayShort(d, ar: context.isAr)),
                      selected: days.contains(d),
                      onSelected: (v) => set(() => v ? days.add(d) : days.remove(d)),
                    ),
                ],
              ),
              const Gap(12),
              FilledButton(onPressed: () => Navigator.pop(context, true), child: Text(context.t('save'))),
            ],
          ),
        ),
      ),
      scroll: true,
    );
    if (ok != true) return;
    final list = [...?_s?.alarms];
    final n = Alarm(hour: t.hour, minute: t.minute, label: label.text.trim(), days: days.toList()..sort());
    if (index == null) {
      list.add(n);
    } else {
      list[index] = n;
    }
    await _save(list);
  }

  @override
  Widget build(BuildContext context) {
    final s = _s;
    return Scaffold(
      appBar: AppBar(title: Text(context.t('alarms'))),
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'add_alarm',
        icon: const Icon(Icons.alarm_add_rounded),
        label: Text(context.t('alarm_add')),
        onPressed: s == null ? null : () => _edit(),
      ),
      body: s == null
          ? const LoadingView()
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
              children: [
                Constrained(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (!LocalNotifier.supported)
                        Card(child: ListTile(leading: const Icon(Icons.info_outline_rounded), title: Text(context.t('reminders_phone_only')))),
                      if (s.alarms.isEmpty) EmptyState(icon: Icons.alarm_rounded, title: context.t('alarm_none')),
                      for (var i = 0; i < s.alarms.length; i++)
                        Card(
                          child: ListTile(
                            onTap: () => _edit(a: s.alarms[i], index: i),
                            leading: const Icon(Icons.alarm_rounded),
                            title: Text(
                              TimeOfDay(hour: s.alarms[i].hour, minute: s.alarms[i].minute).format(context),
                              style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
                            ),
                            subtitle: Text([
                              if (s.alarms[i].label.isNotEmpty) s.alarms[i].label,
                              s.alarms[i].days.isEmpty
                                  ? context.t('alarm_once')
                                  : s.alarms[i].days.map((d) => Dates.weekdayShort(d, ar: context.isAr)).join(' '),
                            ].join(' · ')),
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Switch(
                                  value: s.alarms[i].enabled,
                                  onChanged: (v) => _save([...s.alarms]..[i] = s.alarms[i].copyWith(enabled: v)),
                                ),
                                IconButton(
                                  tooltip: context.t('delete'),
                                  icon: const Icon(Icons.delete_outline_rounded),
                                  onPressed: () => _save([...s.alarms]..removeAt(i)),
                                ),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
    );
  }
}
