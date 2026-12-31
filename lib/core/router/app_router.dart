import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../features/assistant/assistant_page.dart';
import '../../features/auth/auth_pages.dart';
import '../../features/bills/bill_editor_page.dart';
import '../../features/bills/bill_sheet.dart';
import '../../features/bills/resident_bill_page.dart';
import '../../features/building_admin/building_admin_page.dart';
import '../../features/building_admin/my_rent_page.dart';
import '../../features/chat/chat_pages.dart';
import '../../features/deposits/deposits_page.dart';
import '../../features/developers/developers_pages.dart';
import '../../features/developers/projects_pages.dart';
import '../../features/greetings/greetings_pages.dart';
import '../../features/guide/guide_page.dart';
import '../../features/importer/import_page.dart';
import '../../features/inquiries/inquiry_pages.dart';
import '../../features/ledger/ledger_page.dart';
import '../../features/location/location_pages.dart';
import '../../features/maintenance/maintenance_pages.dart';
import '../../features/manager/activity_page.dart';
import '../../features/manager/apartment_settings_page.dart';
import '../../features/manager/dashboard_page.dart';
import '../../features/manager/payments_page.dart';
import '../../features/manager/residents_page.dart';
import '../../features/notifications/notifications_page.dart';
import '../../features/owner/owner_pages.dart';
import '../../features/owner/quick_setup_page.dart';
import '../../features/payments/receipts_pages.dart';
import '../../features/platform/platform_pages.dart';
import '../../features/profile/profile_stepper_page.dart';
import '../../features/recurring/recurring_page.dart';
import '../../features/resident/rules_page.dart';
import '../../features/search/search_page.dart';
import '../../features/settings/more_page.dart';
import '../../features/settings/security_page.dart';
import '../../features/shell/home_shell.dart';
import '../../features/subscription/subscription_pages.dart';
import '../../features/tools/alarms_page.dart';
import '../../features/tools/reminders_page.dart';
import '../../features/tools/todo_page.dart';
import '../../features/tools/tones_page.dart';
import '../../features/verify/id_pages.dart';
import '../models/app_user.dart';
import '../session/session_cubit.dart';
import '../widgets/calculator.dart';

/// URL-based routes (with ids in the path) so a browser refresh on the web
/// lands on the same page.
GoRouter buildRouter(SessionCubit session) {
  return GoRouter(
    initialLocation: '/',
    refreshListenable: _StreamListenable(session.stream),
    redirect: (context, state) {
      final st = session.state.status;
      final loc = state.matchedLocation;
      // Remember where the user was (browser refresh / deep link) and go back
      // there after the session is restored or after login.
      String withFrom(String to) {
        final from = state.uri.queryParameters['from'] ?? state.uri.toString();
        final keep = from.startsWith('/') && !from.startsWith('/splash') && !from.startsWith('/login');
        return keep && from != '/' ? '$to?from=${Uri.encodeComponent(from)}' : to;
      }

      if (st == SessionStatus.unknown) return loc == '/splash' ? null : withFrom('/splash');
      final loggedIn = st == SessionStatus.loggedIn;
      final open = loc == '/login' || loc == '/setup' || loc.startsWith('/developers');
      if (!loggedIn) {
        if (open) return null;
        return withFrom('/login');
      }
      if (loc == '/login' || loc == '/splash') {
        final from = state.uri.queryParameters['from'];
        if (from != null && from.startsWith('/') && !from.startsWith('/login') && !from.startsWith('/splash')) {
          return from;
        }
        return '/';
      }
      return null;
    },
    routes: [
      GoRoute(path: '/splash', builder: (_, _) => const SplashPage()),
      GoRoute(path: '/login', builder: (_, _) => const LoginPage()),
      GoRoute(path: '/setup', builder: (_, _) => const SetupPage()),
      GoRoute(
        path: '/',
        builder: (_, s) => HomeShell(initialTab: int.tryParse(s.uri.queryParameters['tab'] ?? '') ?? 0),
      ),
      GoRoute(path: '/notifications', builder: (_, _) => const NotificationsPage()),
      GoRoute(path: '/profile', builder: (_, _) => const ProfileStepperPage()),
      GoRoute(path: '/appearance', builder: (_, _) => const AppearancePage()),
      GoRoute(path: '/security', builder: (_, _) => const SecurityPage()),
      GoRoute(path: '/developers', builder: (_, _) => const DevelopersPage()),
      GoRoute(path: '/developers/manage', builder: (_, _) => const DevelopersAdminPage()),
      GoRoute(path: '/developers/projects', builder: (_, _) => const ProjectsPage()),
      // v3
      GoRoute(path: '/chats', builder: (_, _) => const ChatsPage()),
      GoRoute(path: '/chat/:cid', builder: (_, s) => ChatRoomPage(chatId: s.pathParameters['cid']!)),
      GoRoute(path: '/search', builder: (_, s) => SearchPage(initial: s.uri.queryParameters['q'] ?? '')),
      GoRoute(path: '/assistant', builder: (_, s) => AssistantPage(voice: s.uri.queryParameters['voice'] == '1')),
      GoRoute(path: '/guide', builder: (_, _) => const GuidePage()),
      GoRoute(path: '/calculator', builder: (_, _) => const CalculatorPage()),
      GoRoute(path: '/id-card', builder: (_, _) => const IdCardPage()),
      // v4
      GoRoute(path: '/reminders', builder: (_, _) => const RemindersPage()),
      GoRoute(path: '/tones', builder: (_, _) => const TonesPage()),
      GoRoute(path: '/alarms', builder: (_, _) => const AlarmsPage()),
      GoRoute(path: '/todo', builder: (_, _) => const TodoPage()),
      GoRoute(path: '/location', builder: (_, _) => const MyLocationPage()),
      GoRoute(path: '/locations', builder: (_, _) => const PeopleLocationsPage()),
      GoRoute(path: '/buildings', builder: (_, _) => const BuildingsPage()),
      // v5
      GoRoute(path: '/quick-setup', builder: (_, s) => QuickSetupPage(buildingId: s.uri.queryParameters['b'])),
      GoRoute(
        path: '/building/:bid',
        builder: (_, s) => BuildingPage(buildingId: s.pathParameters['bid']!),
      ),
      // v6 — owner mode
      GoRoute(path: '/building/:bid/manage', builder: (_, s) => BuildingAdminPage(buildingId: s.pathParameters['bid']!)),
      GoRoute(
        path: '/building/:bid/fees/:aptId',
        builder: (_, s) => AptBuildingFeesPage(buildingId: s.pathParameters['bid']!, aptId: s.pathParameters['aptId']!),
      ),
      GoRoute(path: '/my-rent', builder: (_, _) => const MyRentPage()),
      GoRoute(path: '/platform/subs', builder: (_, _) => const PlatformSubsPage()),
      GoRoute(path: '/greetings', builder: (_, _) => const GreetingsPage()),
      GoRoute(path: '/greetings/:aptId', builder: (_, s) => GreetingsPage(aptId: s.pathParameters['aptId'])),
      GoRoute(
        path: '/subscription/:type/:id',
        builder: (_, s) => MySubscriptionPage(type: s.pathParameters['type']!, id: s.pathParameters['id']!),
      ),
      GoRoute(path: '/platform/users', builder: (_, _) => const AllUsersPage()),
      GoRoute(
        path: '/account/new',
        builder: (_, s) => ProfileStepperPage(
          isNew: true,
          newRole: UserRoleX.parse(s.uri.queryParameters['role']),
          aptId: s.uri.queryParameters['apt'],
        ),
      ),
      GoRoute(
        path: '/account/:uid',
        builder: (_, s) => ProfileStepperPage(userId: s.pathParameters['uid']),
      ),
      GoRoute(
        path: '/apt/:aptId',
        builder: (_, s) => DashboardPage(aptId: s.pathParameters['aptId']!),
        routes: [
          GoRoute(
            path: 'residents',
            builder: (_, s) => ResidentsPage(aptId: s.pathParameters['aptId']!),
          ),
          GoRoute(
            path: 'resident/new',
            builder: (_, s) => ProfileStepperPage(isNew: true, aptId: s.pathParameters['aptId']),
          ),
          GoRoute(
            path: 'resident/:uid',
            builder: (_, s) => ResidentBillPage(
              aptId: s.pathParameters['aptId']!,
              userId: s.pathParameters['uid']!,
            ),
          ),
          GoRoute(
            path: 'resident/:uid/edit',
            builder: (_, s) => ProfileStepperPage(
              userId: s.pathParameters['uid'],
              aptId: s.pathParameters['aptId'],
            ),
          ),
          GoRoute(
            path: 'bill/new',
            builder: (_, s) => BillEditorPage(
              aptId: s.pathParameters['aptId']!,
              presetUserId: s.uri.queryParameters['user'],
              credit: s.uri.queryParameters['credit'] == '1',
              startSplit: s.uri.queryParameters['split'] == '1',
            ),
          ),
          GoRoute(
            path: 'bill/edit',
            builder: (context, s) {
              final args = s.extra is BillEditArgs ? s.extra as BillEditArgs : null;
              if (args == null) {
                // after a browser refresh there is no "extra": go back.
                return ResidentsPage(aptId: s.pathParameters['aptId']!);
              }
              return BillEditorPage(aptId: s.pathParameters['aptId']!, edit: args);
            },
          ),
          GoRoute(
            path: 'recurring',
            builder: (_, s) => RecurringPage(aptId: s.pathParameters['aptId']!),
          ),
          GoRoute(
            path: 'ledger',
            builder: (_, s) => LedgerPage(aptId: s.pathParameters['aptId']!),
          ),
          GoRoute(
            path: 'maintenance',
            builder: (_, s) => MaintenanceListPage(aptId: s.pathParameters['aptId']!),
          ),
          GoRoute(
            path: 'maintenance/:rid',
            builder: (_, s) => MaintenanceDetailPage(
              aptId: s.pathParameters['aptId']!,
              requestId: s.pathParameters['rid']!,
            ),
          ),
          GoRoute(
            path: 'payments',
            builder: (_, s) => PaymentsPage(aptId: s.pathParameters['aptId']!),
          ),
          GoRoute(
            path: 'settings',
            builder: (_, s) => ApartmentSettingsPage(aptId: s.pathParameters['aptId']!),
          ),
          GoRoute(
            path: 'activity',
            builder: (_, s) => ActivityPage(aptId: s.pathParameters['aptId']!),
          ),
          GoRoute(
            path: 'receipts',
            builder: (_, s) => ReceiptsPage(aptId: s.pathParameters['aptId']!),
          ),
          GoRoute(
            path: 'receipt/:rid',
            builder: (_, s) => ReceiptPage(
              aptId: s.pathParameters['aptId']!,
              receiptId: s.pathParameters['rid']!,
            ),
          ),
          GoRoute(
            path: 'inquiries',
            builder: (_, s) => InquiriesPage(aptId: s.pathParameters['aptId']!),
          ),
          GoRoute(
            path: 'inquiry/:iid',
            builder: (_, s) => InquiryDetailPage(
              aptId: s.pathParameters['aptId']!,
              inquiryId: s.pathParameters['iid']!,
            ),
          ),
          GoRoute(
            path: 'rules',
            builder: (_, s) => RulesPage(aptId: s.pathParameters['aptId']!),
          ),
          GoRoute(
            path: 'deposits',
            builder: (_, s) => DepositsPage(aptId: s.pathParameters['aptId']!),
          ),
          GoRoute(
            path: 'import',
            builder: (_, s) => ImportPage(
              aptId: s.pathParameters['aptId']!,
              kind: ImportKind.values.where((k) => k.name == s.uri.queryParameters['kind']).firstOrNull,
            ),
          ),
          GoRoute(
            path: 'ids',
            builder: (_, s) => IdReviewPage(aptId: s.pathParameters['aptId']!),
          ),
        ],
      ),
    ],
    errorBuilder: (context, s) => const HomeShell(),
  );
}

/// Lets go_router re-run `redirect` when the session changes.
class _StreamListenable extends ChangeNotifier {
  late final StreamSubscription<dynamic> _sub;
  SessionStatus? _last;
  _StreamListenable(Stream<SessionState> stream) {
    _sub = stream.listen((s) {
      if (s.status != _last) {
        _last = s.status;
        notifyListeners();
      }
    });
  }

  @override
  void dispose() {
    _sub.cancel();
    super.dispose();
  }
}
