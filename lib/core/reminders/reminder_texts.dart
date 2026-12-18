import 'package:flutter/widgets.dart';

import '../l10n/l10n.dart';
import '../prayer/prayer_times.dart';
import 'reminder_scheduler.dart';

/// Builds the scheduler texts from the app's translations.
ReminderTexts reminderTexts(BuildContext context) => ReminderTexts(
  dailyTitle: context.t('daily_title'),
  prayerTitle: context.t('prayer_now'),
  prayerBody: context.t('prayer_body'),
  prayerNames: {for (final p in Prayer.values) p: context.t('prayer_${p.name}')},
  alarmTitle: context.t('alarm'),
  salawatTitle: context.t('salawat_title'),
  salawatBody: context.t('salawat_body'),
  arabic: context.isAr,
);
