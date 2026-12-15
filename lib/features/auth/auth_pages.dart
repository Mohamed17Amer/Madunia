import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../core/face/face_service.dart';
import '../../core/l10n/l10n.dart';
import '../../core/l10n/labels.dart';
import '../../core/models/app_user.dart';
import '../../core/router/nav.dart';
import '../../core/services/biometric_service.dart';
import '../../core/services/demo_service.dart';
import '../../core/services/platform_repo.dart';
import '../../core/services/users_repo.dart';
import '../../core/session/prefs.dart';
import '../../core/session/session_cubit.dart';
import '../../core/widgets/brand.dart';
import '../../core/widgets/celebration.dart';
import '../../core/widgets/item_actions.dart';
import '../../core/widgets/ui.dart';
import 'face_login.dart';
import 'pin_widgets.dart';

/// Brand mark drawn in code (no image files needed).
class BrandMark extends StatelessWidget {
  final double size;
  const BrandMark({super.key, this.size = 76});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: cs.primary,
        borderRadius: BorderRadius.circular(size * 0.3),
        boxShadow: [BoxShadow(color: cs.primary.withValues(alpha: 0.3), blurRadius: 24, offset: const Offset(0, 10))],
      ),
      child: Stack(
        alignment: Alignment.center,
        children: [
          Icon(Icons.home_rounded, color: cs.onPrimary, size: size * 0.6),
          Positioned(
            bottom: size * 0.22,
            child: Icon(Icons.payments_rounded, color: cs.primary, size: size * 0.22),
          ),
        ],
      ),
    );
  }
}

class SplashPage extends StatelessWidget {
  const SplashPage({super.key});
  @override
  Widget build(BuildContext context) => Scaffold(
    body: Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const BrandMark(),
          const Gap(18),
          Text(context.t('app_name'), style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800)),
          const Gap(24),
          const SizedBox(width: 26, height: 26, child: CircularProgressIndicator(strokeWidth: 2.5)),
          const Gap(40),
          const PoweredBy(),
        ],
      ),
    ),
  );
}

/// Username-only login. Saved accounts on the device appear as one tap.
class LoginPage extends StatefulWidget {
  const LoginPage({super.key});

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  final _ctrl = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _guest() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final cubit = context.read<SessionCubit>();
      final u = await const DemoService().startOrResume();
      await cubit.enterDemo(u);
      if (mounted) celebrate(context, context.t('demo_welcome'), icon: Icons.auto_awesome_rounded);
    } catch (_) {
      if (mounted) setState(() => _error = context.t('demo_failed'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _go([String? username]) async {
    final name = (username ?? _ctrl.text).trim();
    if (name.isEmpty) {
      setState(() => _error = context.t('v_username'));
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final cubit = context.read<SessionCubit>();
    final r = await attemptWithPin(
      context,
      accountName: name,
      attempt: (pin) => cubit.login(name, pin: pin),
    );
    if (!mounted) return;
    setState(() {
      _busy = false;
      _error = r.ok || r.errorKey == 'pin_cancelled'
          ? null
          : context.t(r.errorKey ?? 'err_generic');
    });
  }

  /// Camera face check, then sign in (with the PIN saved on this phone).
  Future<void> _faceLogin(String uid, String username) async {
    final cubit = context.read<SessionCubit>();
    if (!await verifyFace(context, uid) || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final pin = await const FaceService().savedPin(uid);
    final r = await cubit.login(username, pin: pin);
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (!r.ok) {
        // PIN changed elsewhere: fall back to the normal flow.
        _error = r.needsPin ? null : context.t(r.errorKey ?? 'err_generic');
      }
    });
    if (r.needsPin) await _go(username);
  }

  @override
  Widget build(BuildContext context) {
    final accounts = context.select((SessionCubit c) => c.state.accounts);
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Constrained(
              maxWidth: 440,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Center(child: BrandMark()),
                  const Gap(18),
                  Text(
                    context.t('app_name'),
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.w800),
                  ),
                  const Gap(4),
                  Text(
                    context.t('tagline'),
                    textAlign: TextAlign.center,
                    style: TextStyle(color: cs.onSurfaceVariant),
                  ),
                  const Gap(28),
                  if (accounts.isNotEmpty) ...[
                    Text(context.t('saved_accounts'), style: const TextStyle(fontWeight: FontWeight.w700)),
                    const Gap(8),
                    for (final a in accounts)
                      Card(
                        margin: const EdgeInsets.only(bottom: 6),
                        child: ListTile(
                          leading: Avatar(text: a.displayName.isEmpty ? '?' : a.displayName.characters.first),
                          title: Text(a.displayName),
                          subtitle: Text('@${a.username} · ${Labels.role(context, UserRoleX.parse(a.role))}'),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              FutureBuilder<bool>(
                                future: const FaceService().isEnrolled(a.userId),
                                builder: (context, f) => f.data == true
                                    ? IconButton(
                                        tooltip: context.t('face_login_btn'),
                                        icon: Icon(Icons.face_retouching_natural_rounded, color: cs.primary),
                                        onPressed: _busy ? null : () => _faceLogin(a.userId, a.username),
                                      )
                                    : const SizedBox.shrink(),
                              ),
                              FutureBuilder<bool>(
                                future: const BiometricService().isEnabledFor(a.userId),
                                builder: (context, f) => f.data == true
                                    ? Tooltip(
                                        message: context.t('face_login'),
                                        child: Icon(Icons.face_rounded, color: cs.primary),
                                      )
                                    : const SizedBox.shrink(),
                              ),
                              IconButton(
                                tooltip: context.t('remove'),
                                icon: const Icon(Icons.close_rounded),
                                onPressed: () => context.read<SessionCubit>().removeAccount(a.userId),
                              ),
                            ],
                          ),
                          onTap: _busy ? null : () => _go(a.username),
                        ),
                      ),
                    const Gap(16),
                  ],
                  TextField(
                    controller: _ctrl,
                    autofocus: accounts.isEmpty,
                    textDirection: TextDirection.ltr,
                    textInputAction: TextInputAction.go,
                    autofillHints: const [AutofillHints.username],
                    onSubmitted: (_) => _go(),
                    decoration: InputDecoration(
                      labelText: context.t('username'),
                      prefixIcon: const Icon(Icons.alternate_email_rounded),
                    ),
                  ),
                  const Gap(12),
                  FormErrorBanner(_error),
                  FilledButton(
                    onPressed: _busy ? null : () => _go(),
                    child: _busy
                        ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2))
                        : Text(context.t('login')),
                  ),
                  const Gap(10),
                  OutlinedButton.icon(
                    icon: const Icon(Icons.auto_awesome_rounded),
                    label: Text(context.t('demo_try')),
                    onPressed: _busy ? null : _guest,
                  ),
                  Text(
                    context.t('demo_try_hint'),
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                  ),
                  const Gap(12),
                  Text(
                    context.t('login_hint'),
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                  ),
                  const Gap(8),
                  TextButton(
                    onPressed: () => context.open('/setup'),
                    child: Text(context.t('first_setup')),
                  ),
                  TextButton.icon(
                    icon: const Icon(Icons.groups_rounded, size: 18),
                    onPressed: () => context.open('/developers'),
                    label: Text(context.t('dev_team')),
                  ),
                  const Gap(12),
                  const Center(child: PoweredBy()),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// First run: create the platform owner. Needs the setup code passed at
/// build time: --dart-define=SETUP_CODE=xxxx (never stored in the repo).
class SetupPage extends StatefulWidget {
  const SetupPage({super.key});

  @override
  State<SetupPage> createState() => _SetupPageState();
}

class _SetupPageState extends State<SetupPage> {
  static const _code = String.fromEnvironment('SETUP_CODE');
  final _codeCtrl = TextEditingController();
  final _user = TextEditingController();
  final _name = TextEditingController();
  bool? _hasOwner;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    const PlatformRepo().hasPlatformOwner().then((v) {
      if (mounted) setState(() => _hasOwner = v);
    }).catchError((_) {
      if (mounted) setState(() => _hasOwner = false);
    });
  }

  @override
  void dispose() {
    _codeCtrl.dispose();
    _user.dispose();
    _name.dispose();
    super.dispose();
  }

  Future<void> _create() async {
    if (_codeCtrl.text.trim() != _code) {
      setState(() => _error = context.t('err_setup_code'));
      return;
    }
    if (_user.text.trim().length < 2) {
      setState(() => _error = context.t('v_username'));
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      const users = UsersRepo();
      final existing = await users.findByUsername(_user.text);
      if (existing != null) {
        await users.update(existing.id, {'role': UserRole.platformOwner.key});
      } else {
        await users.create(
          username: _user.text,
          fullName: _name.text,
          role: UserRole.platformOwner,
        );
      }
      await Prefs.setOnboarded();
      if (!mounted) return;
      final ok = await context.read<SessionCubit>().login(_user.text);
      if (mounted && ok.ok) context.go('/');
    } catch (_) {
      if (mounted) setState(() => _error = context.t('err_generic'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(context.t('first_setup')), actions: const [ShotButton()]),
      body: _hasOwner == null
          ? const LoadingView()
          : _hasOwner! || _code.isEmpty
              ? EmptyState(
                  icon: Icons.lock_rounded,
                  title: context.t(_hasOwner! ? 'setup_done' : 'setup_disabled'),
                  message: context.t(_hasOwner! ? 'setup_done_hint' : 'setup_disabled_hint'),
                )
              : ListView(
                  padding: const EdgeInsets.all(20),
                  children: [
                    Constrained(
                      maxWidth: 480,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(context.t('setup_intro')),
                          const Gap(16),
                          TextField(
                            controller: _codeCtrl,
                            obscureText: true,
                            decoration: InputDecoration(labelText: context.t('setup_code')),
                          ),
                          const Gap(10),
                          TextField(
                            controller: _user,
                            textDirection: TextDirection.ltr,
                            decoration: InputDecoration(labelText: context.t('username')),
                          ),
                          const Gap(10),
                          TextField(
                            controller: _name,
                            decoration: InputDecoration(labelText: context.t('full_name')),
                          ),
                          const Gap(16),
                          FormErrorBanner(_error),
                          FilledButton(onPressed: _busy ? null : _create, child: Text(context.t('create'))),
                        ],
                      ),
                    ),
                  ],
                ),
    );
  }
}
