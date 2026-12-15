import 'package:flutter/material.dart';

import '../../core/l10n/l10n.dart';
import '../../core/location/location_service.dart';
import '../../core/notify/local_notifier.dart';
import '../../core/prayer/prayer_times.dart';
import '../../core/reminders/daily_messages.dart';
import '../../core/reminders/reminder_scheduler.dart';
import '../../core/reminders/reminder_settings.dart';
import '../../core/reminders/reminder_texts.dart';
import '../../core/widgets/ui.dart';
import '../location/location_pages.dart' show locErrorKey;

/// Morning message / adhkar + prayer-time reminders, on the phone itself.
class RemindersPage extends StatefulWidget {
  const RemindersPage({super.key});

  @override
  State<RemindersPage> createState() => _RemindersPageState();
}

class _RemindersPageState extends State<RemindersPage> {
  ReminderSettings? _s;
  bool _locating = false;

  @override
  void initState() {
    super.initState();
    ReminderStore.load().then((s) => mounted ? setState(() => _s = s) : null);
  }

  Future<void> _save(ReminderSettings s) async {
    setState(() => _s = s);
    await ReminderStore.save(s);
    if (!mounted) return;
    await LocalNotifier.instance.requestPermission();
    if (!mounted) return;
    await ReminderScheduler.rescheduleAll(s, reminderTexts(context));
  }

  Future<void> _locate() async {
    setState(() => _locating = true);
    final (pos, err) = await LocationService.instance.current();
    if (!mounted) return;
    setState(() => _locating = false);
    if (err != null) {
      showSnack(context, context.t(locErrorKey(err)), error: true);
      return;
    }
    await _save(_s!.copyWith(lat: pos!.latitude, lng: pos.longitude, place: context.t('prayer_my_place')));
  }

  String _hm(DateTime d) => '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final s = _s;
    return Scaffold(
      appBar: AppBar(title: Text(context.t('reminders'))),
      body: s == null
          ? const LoadingView()
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Constrained(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (!LocalNotifier.supported)
                        Card(child: ListTile(leading: const Icon(Icons.info_outline_rounded), title: Text(context.t('reminders_phone_only')))),
                      Card(
                        child: SwitchListTile(
                          secondary: const Icon(Icons.notifications_active_rounded),
                          value: s.phoneNotifications,
                          onChanged: (v) => _save(s.copyWith(phoneNotifications: v)),
                          title: Text(context.t('phone_notifs')),
                          subtitle: Text(context.t('phone_notifs_hint')),
                        ),
                      ),
                      SectionTitle(context.t('daily_title')),
                      Card(
                        child: Column(
                          children: [
                            SwitchListTile(
                              value: s.dailyOn,
                              onChanged: (v) => _save(s.copyWith(dailyOn: v)),
                              title: Text(context.t('daily_on')),
                              subtitle: Text(DailyMessages.forDay(DateTime.now(), arabic: context.isAr), maxLines: 3),
                            ),
                            ListTile(
                              leading: const Icon(Icons.schedule_rounded),
                              title: Text(context.t('daily_time')),
                              trailing: Text('${s.dailyHour.toString().padLeft(2, '0')}:${s.dailyMinute.toString().padLeft(2, '0')}'),
                              onTap: () async {
                                final t = await showTimePicker(context: context, initialTime: TimeOfDay(hour: s.dailyHour, minute: s.dailyMinute));
                                if (t != null) await _save(s.copyWith(dailyHour: t.hour, dailyMinute: t.minute));
                              },
                            ),
                          ],
                        ),
                      ),
                      SectionTitle(context.t('prayer_title')),
                      Card(
                        child: Column(
                          children: [
                            SwitchListTile(
                              value: s.prayerOn,
                              onChanged: (v) => _save(s.copyWith(prayerOn: v)),
                              title: Text(context.t('prayer_on')),
                              subtitle: Text(context.t('prayer_on_hint')),
                            ),
                            ListTile(
                              leading: const Icon(Icons.place_rounded),
                              title: Text(s.lat == null ? context.t('prayer_cairo') : (s.place.isEmpty ? context.t('prayer_my_place') : s.place)),
                              subtitle: Text(context.t('prayer_method')),
                              trailing: _locating
                                  ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                                  : TextButton(onPressed: _locate, child: Text(context.t('prayer_use_location'))),
                            ),
                            const Divider(height: 1),
                            for (final e in s.calculator.forDay(DateTime.now()).entries)
                              ListTile(
                                dense: true,
                                leading: Checkbox(
                                  value: s.prayers.contains(e.key),
                                  onChanged: (v) => _save(s.copyWith(prayers: v == true ? {...s.prayers, e.key} : ({...s.prayers}..remove(e.key)))),
                                ),
                                title: Text(context.t('prayer_${e.key.name}')),
                                subtitle: (s.offsets[e.key] ?? 0) == 0 ? null : Text(context.tf('prayer_offset_n', {'n': s.offsets[e.key]!})),
                                trailing: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    IconButton(
                                      icon: const Icon(Icons.remove_rounded, size: 18),
                                      onPressed: () => _save(s.copyWith(offsets: {...s.offsets, e.key: (s.offsets[e.key] ?? 0) - 1})),
                                    ),
                                    Text(_hm(e.value.add(Duration(minutes: s.offsets[e.key] ?? 0))), style: const TextStyle(fontWeight: FontWeight.w700)),
                                    IconButton(
                                      icon: const Icon(Icons.add_rounded, size: 18),
                                      onPressed: () => _save(s.copyWith(offsets: {...s.offsets, e.key: (s.offsets[e.key] ?? 0) + 1})),
                                    ),
                                  ],
                                ),
                              ),
                          ],
                        ),
                      ),
                      const Gap(8),
                      OutlinedButton.icon(
                        icon: const Icon(Icons.notifications_active_rounded),
                        label: Text(context.t('reminders_test')),
                        onPressed: () async {
                          await LocalNotifier.instance.requestPermission();
                          if (!context.mounted) return;
                          await LocalNotifier.instance.show(
                            NotifyIds.live - 1,
                            context.t('prayer_now').replaceAll('{p}', context.t('prayer_${Prayer.asr.name}')),
                            context.t('prayer_body'),
                            channel: NotifyChannel.prayer,
                          );
                        },
                      ),
                      const Gap(6),
                      Text(context.t('reminders_note'), style: const TextStyle(fontSize: 12)),
                    ],
                  ),
                ),
              ],
            ),
    );
  }
}
