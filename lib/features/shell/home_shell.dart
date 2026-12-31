import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../core/l10n/l10n.dart';
import '../../core/models/app_user.dart';
import '../../core/router/nav.dart';
import '../../core/services/demo_service.dart';
import '../../core/session/prefs.dart';
import '../../core/session/session_cubit.dart';
import '../../core/widgets/brand.dart';
import '../../core/widgets/item_actions.dart';
import '../../core/widgets/net_status.dart';
import '../../core/widgets/ui.dart';
import '../bills/resident_bill_page.dart';
import '../chat/chat_pages.dart';
import '../greetings/greetings_pages.dart';
import '../maintenance/maintenance_pages.dart';
import '../manager/dashboard_page.dart';
import '../manager/residents_page.dart';
import '../notifications/notifications_page.dart';
import '../owner/owner_pages.dart';
import '../platform/platform_pages.dart';
import '../resident/resident_home_page.dart';
import '../settings/more_page.dart';
import '../verify/id_pages.dart';
import 'background_services.dart';

class _Tab {
  final IconData icon;
  final IconData selectedIcon;
  final String label;
  final Widget page;
  final bool chatBadge;
  const _Tab(this.icon, this.selectedIcon, this.label, this.page, {this.chatBadge = false});

  Widget iconWidget(bool selected) {
    final i = Icon(selected ? selectedIcon : icon);
    return chatBadge ? ChatUnreadBadge(child: i) : i;
  }
}

/// Main screen. Tabs depend on the role:
/// platform owner > building owner > manager > resident.
class HomeShell extends StatefulWidget {
  final int initialTab;
  const HomeShell({super.key, this.initialTab = 0});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  late int _index = widget.initialTab;
  String? _lastUid;
  bool _pinNudgeHidden = false;
  int _refreshTick = 0;

  /// Changes the tab and writes it in the web address, so a browser refresh
  /// opens the same tab again.
  void _selectTab(int i) {
    setState(() => _index = i);
    if (kIsWeb) {
      SystemNavigator.routeInformationUpdated(
        uri: Uri(path: '/', queryParameters: {'tab': '$i'}),
        replace: true,
      );
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await _maybeShowIntro();
      if (!mounted) return;
      final me = context.read<SessionCubit>().state.user;
      if (me != null) await BackgroundServices.instance.start(context, me);
      if (mounted) await GreetingGate.check(context);
    });
  }

  @override
  void dispose() {
    // signed out / switched: stop phone notifications for this account
    BackgroundServices.instance.stop();
    super.dispose();
  }

  /// Short role-based tips, shown once per device.
  Future<void> _maybeShowIntro() async {
    if (await Prefs.onboarded()) return;
    if (!mounted) return;
    final me = context.read<SessionCubit>().state.user;
    if (me == null) return;
    final keys = switch (me.role) {
      UserRole.resident => const ['intro_r1', 'intro_r2', 'intro_r3', 'long_press_hint'],
      UserRole.manager => const ['intro_m1', 'intro_m2', 'intro_m3', 'intro_m4', 'long_press_hint'],
      UserRole.buildingOwner => const ['intro_o1', 'intro_o2', 'long_press_hint'],
      UserRole.platformOwner => const ['intro_p1', 'intro_p2', 'long_press_hint'],
    };
    await showDialog<void>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(context.t('intro_title')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final k in keys)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(Icons.check_circle_rounded, size: 20),
                    const Gap(8),
                    Expanded(child: Text(context.t(k))),
                  ],
                ),
              ),
          ],
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(c),
            child: Text(context.t('intro_ok')),
          ),
        ],
      ),
    );
    await Prefs.setOnboarded();
  }

  List<_Tab> _tabs(BuildContext context, AppUser me, String? aptId) {
    final more = _Tab(Icons.menu_rounded, Icons.menu_open_rounded, context.t('more'), const MorePage());
    final chats = _Tab(Icons.forum_outlined, Icons.forum_rounded, context.t('chats'), const ChatsPage(embedded: true), chatBadge: true);
    final noApt = EmptyState(
      icon: Icons.home_work_outlined,
      title: context.t('no_apartment'),
      message: context.t('no_apartment_hint'),
    );
    switch (me.role) {
      case UserRole.platformOwner:
        return [
          _Tab(Icons.space_dashboard_outlined, Icons.space_dashboard_rounded, context.t('platform'), const PlatformHomePage()),
          _Tab(Icons.apartment_outlined, Icons.apartment_rounded, context.t('buildings'), const BuildingsPage(embedded: true)),
          chats,
          _Tab(Icons.notifications_outlined, Icons.notifications_rounded, context.t('notifications'), const NotificationsPage(embedded: true)),
          more,
        ];
      case UserRole.buildingOwner:
        return [
          _Tab(Icons.apartment_outlined, Icons.apartment_rounded, context.t('buildings'), const BuildingsPage(embedded: true)),
          chats,
          _Tab(Icons.notifications_outlined, Icons.notifications_rounded, context.t('notifications'), const NotificationsPage(embedded: true)),
          more,
        ];
      case UserRole.manager:
        if (aptId == null) return [_Tab(Icons.home_outlined, Icons.home_rounded, context.t('home'), noApt), chats, more];
        return [
          _Tab(Icons.space_dashboard_outlined, Icons.space_dashboard_rounded, context.t('dashboard'),
              DashboardPage(aptId: aptId, embedded: true)),
          _Tab(Icons.group_outlined, Icons.group_rounded, context.t('residents'),
              ResidentsPage(aptId: aptId, embedded: true)),
          _Tab(Icons.receipt_long_outlined, Icons.receipt_long_rounded, context.t('my_bill'),
              ResidentBillPage(aptId: aptId, userId: me.id, embedded: true)),
          chats,
          more,
        ];
      case UserRole.resident:
        if (aptId == null) return [_Tab(Icons.home_outlined, Icons.home_rounded, context.t('home'), noApt), chats, more];
        return [
          _Tab(Icons.home_outlined, Icons.home_rounded, context.t('home'),
              ResidentHomePage(aptId: aptId, onOpenBill: () => setState(() => _index = 1))),
          _Tab(Icons.receipt_long_outlined, Icons.receipt_long_rounded, context.t('my_bill'),
              ResidentBillPage(aptId: aptId, userId: me.id, embedded: true)),
          _Tab(Icons.build_outlined, Icons.build_rounded, context.t('maintenance'),
              MaintenanceListPage(aptId: aptId, embedded: true)),
          chats,
          more,
        ];
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<SessionCubit>().state;
    final me = s.user;
    if (me == null) return const Scaffold(body: LoadingView());
    if (_lastUid != null && _lastUid != me.id) _index = 0;
    _lastUid = me.id;
    final tabs = _tabs(context, me, me.apartmentId);
    if (_index >= tabs.length) _index = 0;
    final wide = MediaQuery.sizeOf(context).width >= 900;
    final title = me.isBuildingOwner ? context.t('app_name') : (s.apartment?.name ?? context.t('app_name'));

    // Keyed by user + apartment so "switch user" rebuilds every tab cleanly.
    final body = KeyedSubtree(
      key: ValueKey('${me.id}_${me.apartmentId}_${me.role.key}_$_refreshTick'),
      child: IndexedStack(
        index: _index,
        children: [for (final t in tabs) t.page],
      ),
    );

    // National ID: banner while the 10 days run, the app pauses after that.
    final Widget body1 = me.idOverdue ? IdGate(user: me) : body;
    final idBar = me.idMissing && !me.idOverdue
        ? IdStatusCard(user: me, onTap: () => context.open('/id-card'))
        : null;

    // Managers and owners hold everyone's money data: nudge them to lock it.
    final nudge = me.isManager && !me.hasPin && !_pinNudgeHidden && !me.isDemo;
    final demoBar = me.isDemo
        ? Material(
            color: const Color(0xFFB8935A).withValues(alpha: 0.18),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 6, 8, 6),
              child: Row(
                children: [
                  const Icon(Icons.auto_awesome_rounded, size: 20),
                  const Gap(8),
                  Expanded(child: Text(context.t('demo_banner'), style: const TextStyle(fontSize: 12.5))),
                  FilledButton(
                    style: FilledButton.styleFrom(visualDensity: VisualDensity.compact),
                    onPressed: Brand.contact,
                    child: Text(context.t('demo_subscribe')),
                  ),
                  IconButton(
                    tooltip: context.t('demo_exit'),
                    icon: const Icon(Icons.logout_rounded),
                    onPressed: () async {
                      final cubit = context.read<SessionCubit>();
                      await const DemoService().forget();
                      for (final a in [...cubit.state.accounts]) {
                        final u = cubit.state.user;
                        if (u != null && a.userId == u.id) await cubit.removeAccount(a.userId);
                      }
                      await cubit.logout();
                    },
                  ),
                ],
              ),
            ),
          )
        : null;
    final content0 = nudge
        ? Column(
            children: [
              Material(
                color: Theme.of(context).colorScheme.errorContainer,
                child: ListTile(
                  dense: true,
                  leading: const Icon(Icons.lock_open_rounded),
                  title: Text(context.t('pin_nudge')),
                  onTap: () => context.open('/security'),
                  trailing: IconButton(
                    tooltip: context.t('later'),
                    icon: const Icon(Icons.close_rounded),
                    onPressed: () => setState(() => _pinNudgeHidden = true),
                  ),
                ),
              ),
              Expanded(child: body1),
            ],
          )
        : body1;
    final content = Column(
      children: [
        const OfflineBanner(),
        ?demoBar,
        ?idBar,
        Expanded(child: content0),
      ],
    );

    return FreshNotificationListener(
      child: Scaffold(
        appBar: AppBar(
          title: Text(tabs[_index].label == context.t('more') ? context.t('more') : title),
          actions: [
            IconButton(
              tooltip: context.t('search'),
              icon: const Icon(Icons.search_rounded),
              onPressed: () => context.open('/search'),
            ),
            IconButton(
              tooltip: context.t('assistant'),
              icon: const Icon(Icons.smart_toy_outlined),
              onPressed: () => context.open('/assistant'),
            ),
            NotificationBell(onTap: () => context.open('/notifications')),
            IconButton(
              tooltip: context.t('refresh'),
              icon: const Icon(Icons.refresh_rounded),
              // Reloads the tabs and stays on the same one.
              onPressed: () => setState(() => _refreshTick++),
            ),
            const ShotButton(),
            IconButton(
              tooltip: context.t('switch_user'),
              icon: const Icon(Icons.switch_account_rounded),
              onPressed: () => showSwitchUserSheet(context),
            ),
            const Gap(4),
          ],
        ),
        body: wide
            ? Row(
                children: [
                  NavigationRail(
                    selectedIndex: _index,
                    labelType: NavigationRailLabelType.all,
                    trailing: const Padding(
                      padding: EdgeInsets.only(top: 24),
                      child: PoweredBy(compact: true),
                    ),
                    onDestinationSelected: _selectTab,
                    destinations: [
                      for (final t in tabs)
                        NavigationRailDestination(
                          icon: t.iconWidget(false),
                          selectedIcon: t.iconWidget(true),
                          label: Text(t.label),
                        ),
                    ],
                  ),
                  const VerticalDivider(width: 1),
                  Expanded(child: content),
                ],
              )
            : content,
        bottomNavigationBar: wide
            ? null
            : NavigationBar(
                selectedIndex: _index,
                onDestinationSelected: _selectTab,
                destinations: [
                  for (final t in tabs)
                    NavigationDestination(
                      icon: t.iconWidget(false),
                      selectedIcon: t.iconWidget(true),
                      label: t.label,
                    ),
                ],
              ),
      ),
    );
  }
}
