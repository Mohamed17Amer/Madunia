import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:madunia_face/madunia_face.dart';

import '../../core/l10n/l10n.dart';
import '../../core/l10n/labels.dart';
import '../../core/models/app_user.dart';
import '../../core/router/nav.dart';
import '../../core/session/perms.dart';
import '../../core/session/session_cubit.dart';
import '../../core/session/settings_cubit.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/launch.dart';
import '../../core/widgets/brand.dart';
import '../../core/widgets/item_actions.dart';
import '../../core/widgets/ui.dart';
import '../auth/pin_widgets.dart';
import '../location/ride_sheet.dart';
import 'account_deletion.dart';

/// Profile, switch user, appearance, language, logout.
class MorePage extends StatelessWidget {
  const MorePage({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<SessionCubit>().state;
    final me = s.user;
    if (me == null) return const LoadingView();
    final cs = Theme.of(context).colorScheme;
    final apt = s.apartment;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
      children: [
        Constrained(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Card(
                child: ListTile(
                  contentPadding: const EdgeInsets.all(14),
                  leading: Avatar(text: me.initials, color: me.avatarColor, userId: me.id, photoRev: me.photoRev, size: 52),
                  title: Text(me.displayName, style: const TextStyle(fontWeight: FontWeight.w800)),
                  subtitle: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('@${me.uniqueName} · ${Labels.role(context, me.role)}'),
                      const Gap(6),
                      LinearProgressIndicator(
                        value: me.profileCompletion,
                        minHeight: 4,
                        borderRadius: BorderRadius.circular(4),
                      ),
                      const Gap(2),
                      Text(
                        context.tf('profile_pct', {'n': (me.profileCompletion * 100).round()}),
                        style: const TextStyle(fontSize: 11),
                      ),
                    ],
                  ),
                  trailing: IconButton(
                    tooltip: context.t('copy_username'),
                    icon: const Icon(Icons.copy_rounded),
                    onPressed: () async {
                      await Launch.copy(me.uniqueName);
                      if (context.mounted) showSnack(context, context.t('copied'));
                    },
                  ),
                  onTap: () => context.open('/profile'),
                ),
              ),
              const Gap(12),
              _Group(children: [
                _Item(Icons.badge_rounded, context.t('my_profile'), () => context.open('/profile')),
                _Item(Icons.notifications_rounded, context.t('notifications'), () => context.open('/notifications')),
                if (apt != null) ...[
                  _Item(Icons.rule_rounded, context.t('rules'), () => context.open('/apt/${apt.id}/rules')),
                  _Item(Icons.forum_rounded, context.t('inquiries'), () => context.open('/apt/${apt.id}/inquiries')),
                  _Item(Icons.receipt_rounded, context.t('receipts'), () => context.open('/apt/${apt.id}/receipts')),
                  if (Perms.canManageApartment(me, apt))
                    _Item(Icons.workspace_premium_rounded, context.t('sub_title'),
                        () => context.open('/subscription/apartment/${apt.id}')),
                  if (Perms.canManageApartment(me, apt))
                    _Item(Icons.celebration_rounded, context.t('greet_title'),
                        () => context.open('/greetings/${apt.id}')),
                  _Item(Icons.receipt_long_rounded, context.t('my_bill'),
                      () => context.open('/apt/${apt.id}/resident/${me.id}')),
                  if (apt.buildingId != null && apt.buildingId!.isNotEmpty)
                    _Item(Icons.payments_rounded, context.t('ba_building_fees'),
                        () => context.open('/building/${apt.buildingId}/fees/${apt.id}')),
                ],
                if (me.rentRef.isNotEmpty) _Item(Icons.key_rounded, context.t('ba_my_rent'), () => context.open('/my-rent')),
                if (me.isBuildingOwner) ...[
                  _Item(Icons.bolt_rounded, context.t('quick_setup'), () => context.open('/quick-setup')),
                  _Item(Icons.apartment_rounded, context.t('ba_buildings_manage'), () => context.open('/buildings')),
                ],
                _Item(Icons.credit_card_rounded, context.t('id_title'), () => context.open('/id-card')),
              ]),
              // Manager tools (v3) and powers given to a resident.
              if (apt != null && (me.isManager || me.extraPerms.isNotEmpty)) ...[
                const Gap(12),
                _Group(children: [
                  if (me.isManager) _Item(Icons.savings_rounded, context.t('deposits'), () => context.open('/apt/${apt.id}/deposits')),
                  if (me.isManager || me.has(AppPerm.ids))
                    _Item(Icons.verified_user_rounded, context.t('id_review'), () => context.open('/apt/${apt.id}/ids')),
                  if (me.isManager) _Item(Icons.upload_file_rounded, context.t('import_title'), () => context.open('/apt/${apt.id}/import')),
                  if (!me.isManager && me.has(AppPerm.ledger)) _Item(Icons.account_balance_rounded, context.t('perm_ledger'), () => context.open('/apt/${apt.id}/ledger')),
                  if (!me.isManager && me.has(AppPerm.residents)) _Item(Icons.group_rounded, context.t('perm_residents'), () => context.open('/apt/${apt.id}/residents')),
                  if (!me.isManager && me.has(AppPerm.receipts)) _Item(Icons.fact_check_rounded, context.t('perm_receipts'), () => context.open('/apt/${apt.id}/payments')),
                  if (!me.isManager && me.has(AppPerm.bills)) _Item(Icons.event_repeat_rounded, context.t('perm_bills'), () => context.open('/apt/${apt.id}/recurring')),
                  if (!me.isManager && me.has(AppPerm.maintenance)) _Item(Icons.build_rounded, context.t('perm_maintenance'), () => context.open('/apt/${apt.id}/maintenance')),
                ]),
              ],
              const Gap(12),
              // Search, chats and the assistant are in the top bar / tabs, so not repeated here.
              _Group(children: [
                _Item(Icons.sos_rounded, context.t('my_location'), () => context.open('/location')),
                _Item(Icons.local_taxi_rounded, context.t('ride_title'), () => showRideSheet(context)),
                if (me.isManager) _Item(Icons.share_location_rounded, context.t('people_locations'), () => context.open('/locations')),
              ]),
              const Gap(12),
              _Group(children: [
                _Item(Icons.mosque_rounded, context.t('reminders'), () => context.open('/reminders')),
                _Item(Icons.library_music_rounded, context.t('tones_title'), () => context.open('/tones')),
                _Item(Icons.alarm_rounded, context.t('alarms'), () => context.open('/alarms')),
                _Item(Icons.checklist_rounded, context.t('todo_title'), () => context.open('/todo')),
                _Item(Icons.calculate_rounded, context.t('calculator'), () => context.open('/calculator')),
                _Item(Icons.mic_rounded, context.t('voice_command'), () => context.open('/assistant?voice=1')),
                _Item(Icons.menu_book_rounded, context.t('guide'), () => context.open('/guide')),
              ]),
              const Gap(12),
              _Group(children: [
                _Item(
                  me.hasPin ? Icons.lock_rounded : Icons.lock_open_rounded,
                  context.t(me.hasPin ? 'pin_on' : 'pin_off'),
                  () => context.open('/security'),
                  color: me.hasPin ? null : const Color(0xFFC0563A),
                ),
                _Item(Icons.switch_account_rounded, context.t('switch_user'), () => showSwitchUserSheet(context)),
                _Item(Icons.palette_rounded, context.t('appearance'), () => context.open('/appearance')),
                _Item(Icons.groups_rounded, context.t('dev_team'), () => context.open('/developers')),
                _Item(Icons.work_rounded, context.t('our_work'), () => context.open('/developers/projects')),
                _Item(Icons.privacy_tip_rounded, context.t('privacy_policy'), openPrivacy),
                _Item(
                  Icons.translate_rounded,
                  context.isAr ? 'English' : 'العربية',
                  () => context.read<SettingsCubit>().setLocale(context.isAr ? 'en' : 'ar'),
                ),
              ]),
              const Gap(12),
              _Group(children: [
                if (!me.isPlatformOwner)
                  _Item(Icons.person_remove_rounded, context.t('delete_account'),
                      () => requestAccountDeletion(context, me, managerId: apt?.managerId), color: cs.error),
                _Item(Icons.logout_rounded, context.t('logout'), () async {
                  final ok = await confirm(context, title: context.t('logout_q'));
                  if (ok && context.mounted) await context.read<SessionCubit>().logout();
                }, color: cs.error),
              ]),
              const Gap(20),
              const Center(child: PoweredBy()),
              Center(
                child: Text(
                  'Madunia 5.0${FaceEngine.included ? '' : ' Lite'} · ${Brand.phone}',
                  textDirection: TextDirection.ltr,
                  style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _Item {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final Color? color;
  const _Item(this.icon, this.label, this.onTap, {this.color});
}

class _Group extends StatelessWidget {
  final List<_Item> children;
  const _Group({required this.children});

  @override
  Widget build(BuildContext context) => Card(
    clipBehavior: Clip.antiAlias,
    child: Column(
      children: [
        for (var i = 0; i < children.length; i++) ...[
          if (i > 0) const Divider(height: 1, indent: 56),
          ListTile(
            leading: Icon(children[i].icon, color: children[i].color),
            title: Text(children[i].label, style: TextStyle(color: children[i].color)),
            trailing: const Icon(Icons.chevron_left_rounded),
            onTap: children[i].onTap,
          ),
        ],
      ],
    ),
  );
}

/// Saved accounts on this device; tap to switch, or add another.
Future<void> showSwitchUserSheet(BuildContext context) => showAppSheet<void>(
  context,
  BlocBuilder<SessionCubit, SessionState>(
    builder: (context, s) => Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(context.t('switch_user'), style: Theme.of(context).textTheme.titleLarge),
          const Gap(10),
          for (final a in s.accounts)
            Card(
              margin: const EdgeInsets.only(bottom: 6),
              child: ListTile(
                leading: Avatar(text: a.displayName.isEmpty ? '?' : a.displayName.characters.first, size: 38),
                title: Text(a.displayName),
                subtitle: Text('@${a.username} · ${Labels.role(context, UserRoleX.parse(a.role))}'),
                trailing: a.userId == s.user?.id
                    ? const Icon(Icons.check_circle_rounded, color: Color(0xFF2E7D6B))
                    : IconButton(
                        icon: const Icon(Icons.close_rounded),
                        onPressed: () => context.read<SessionCubit>().removeAccount(a.userId),
                      ),
                onTap: a.userId == s.user?.id
                    ? null
                    : () async {
                        final cubit = context.read<SessionCubit>();
                        final r = await attemptWithPin(
                          context,
                          accountName: a.displayName,
                          attempt: (pin, code) => cubit.switchTo(a, pin: pin, code: code),
                        );
                        if (!context.mounted) return;
                        if (r.ok) {
                          Navigator.pop(context);
                        } else if (r.errorKey != 'pin_cancelled') {
                          showSnack(context, context.t(r.errorKey ?? 'err_generic'), error: true);
                        }
                      },
              ),
            ),
          const Gap(6),
          OutlinedButton.icon(
            icon: const Icon(Icons.person_add_alt_rounded),
            label: Text(context.t('add_account_login')),
            onPressed: () async {
              final cubit = context.read<SessionCubit>();
              Navigator.pop(context);
              await cubit.logout();
            },
          ),
        ],
      ),
    ),
  ),
);

/// Theme, colour, text size, rotating item colours.
class AppearancePage extends StatelessWidget {
  const AppearancePage({super.key});

  static const _seeds = <Color>[
    AppTheme.seed,
    Color(0xFF3B6FB6),
    Color(0xFF6B4FA0),
    Color(0xFFB0416A),
    Color(0xFFC0563A),
    Color(0xFF9C6B3C),
    Color(0xFF2B8FA8),
    Color(0xFF4A5A7A),
  ];

  @override
  Widget build(BuildContext context) {
    final s = context.watch<SettingsCubit>().state;
    final c = context.read<SettingsCubit>();
    return Scaffold(
      appBar: AppBar(title: Text(context.t('appearance')), actions: const [ShotButton()]),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Constrained(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SectionTitle(context.t('theme')),
                SegmentedButton<ThemeMode>(
                  segments: [
                    ButtonSegment(value: ThemeMode.light, icon: const Icon(Icons.light_mode_rounded), label: Text(context.t('light'))),
                    ButtonSegment(value: ThemeMode.dark, icon: const Icon(Icons.dark_mode_rounded), label: Text(context.t('dark'))),
                    ButtonSegment(value: ThemeMode.system, icon: const Icon(Icons.brightness_auto_rounded), label: Text(context.t('system'))),
                  ],
                  selected: {s.themeMode},
                  onSelectionChanged: (v) => c.setThemeMode(v.first),
                ),
                SectionTitle(context.t('main_color')),
                Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  children: [
                    for (final col in _seeds)
                      InkWell(
                        borderRadius: BorderRadius.circular(30),
                        onTap: () => c.setSeed(col),
                        child: CircleAvatar(
                          radius: 22,
                          backgroundColor: col,
                          child: s.seed.toARGB32() == col.toARGB32()
                              ? const Icon(Icons.check_rounded, color: Colors.white)
                              : null,
                        ),
                      ),
                  ],
                ),
                SectionTitle(context.t('rotate_colors')),
                Text(context.t('rotate_colors_hint')),
                const Gap(8),
                ChoiceRow<int>(
                  values: const [0, 4, 15, 60],
                  selected: s.rotateSeconds,
                  label: (v) => v == 0 ? context.t('off') : context.tf('every_n_sec', {'n': v}),
                  onChanged: c.setRotateSeconds,
                ),
                SectionTitle(context.t('text_size')),
                Slider(
                  value: s.textScale,
                  min: 0.85,
                  max: 1.4,
                  divisions: 11,
                  label: '${(s.textScale * 100).round()}%',
                  onChanged: c.setTextScale,
                ),
                SectionTitle(context.t('language')),
                SegmentedButton<String>(
                  segments: const [
                    ButtonSegment(value: 'ar', label: Text('العربية')),
                    ButtonSegment(value: 'en', label: Text('English')),
                  ],
                  selected: {s.locale.languageCode},
                  onSelectionChanged: (v) => c.setLocale(v.first),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
