import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:go_router/go_router.dart';

import 'core/router/app_router.dart';
import 'core/session/session_cubit.dart';
import 'core/session/settings_cubit.dart';
import 'core/theme/app_theme.dart';
import 'core/widgets/item_actions.dart';
import 'core/widgets/keyboard.dart';
import 'features/notifications/inbox_cubit.dart';

class MaduniaApp extends StatefulWidget {
  final SessionCubit session;
  final SettingsCubit settings;
  const MaduniaApp({super.key, required this.session, required this.settings});

  @override
  State<MaduniaApp> createState() => _MaduniaAppState();
}

class _MaduniaAppState extends State<MaduniaApp> {
  late final GoRouter _router = buildRouter(widget.session);

  @override
  void dispose() {
    _router.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MultiBlocProvider(
      providers: [
        BlocProvider.value(value: widget.session),
        BlocProvider.value(value: widget.settings),
      ],
      child: BlocBuilder<SettingsCubit, SettingsState>(
        builder: (context, s) => MaterialApp.router(
          title: 'Madunia',
          debugShowCheckedModeBanner: false,
          routerConfig: _router,
          locale: s.locale,
          supportedLocales: const [Locale('ar'), Locale('en')],
          localizationsDelegates: const [
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          themeMode: s.themeMode,
          theme: AppTheme.light(s.seed),
          darkTheme: AppTheme.dark(s.seed),
          builder: (context, child) {
            final media = MediaQuery.of(context);
            final scaled = MediaQuery(
              data: media.copyWith(textScaler: TextScaler.linear(s.textScale)),
              // One boundary for the whole app: the screenshot button captures it.
              child: EscapeToPop(
                canPop: _router.canPop,
                pop: _router.pop,
                child: FocusKeeper(
                  child: RepaintBoundary(key: appShotKey, child: child ?? const SizedBox.shrink()),
                ),
              ),
            );
            // One live inbox per signed-in user, available to every route.
            return BlocBuilder<SessionCubit, SessionState>(
              buildWhen: (a, b) => a.user?.id != b.user?.id,
              builder: (context, ss) {
                // Always provided (empty when signed out) so no page can miss it.
                final uid = ss.user?.id ?? '';
                return BlocProvider<InboxCubit>(
                  key: ValueKey('inbox_$uid'),
                  create: (_) => InboxCubit(uid),
                  child: scaled,
                );
              },
            );
          },
        ),
      ),
    );
  }
}
