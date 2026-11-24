import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../core/l10n/l10n.dart';
import '../../core/services/auth_service.dart';
import '../../core/session/session_cubit.dart';
import '../../core/widgets/ui.dart';
import '../auth/pin_widgets.dart';

/// Turn the PIN on / change it / remove it for the signed-in account.
class SecurityPage extends StatefulWidget {
  const SecurityPage({super.key});

  @override
  State<SecurityPage> createState() => _SecurityPageState();
}

class _SecurityPageState extends State<SecurityPage> {
  static const _auth = AuthService();
  bool _busy = false;

  Future<void> _run(Future<void> Function() job, String okKey) async {
    setState(() => _busy = true);
    try {
      await job();
      if (mounted) showSnack(context, context.t(okKey));
    } on PinError catch (e) {
      if (mounted) showSnack(context, context.t(e.key), error: true);
    } catch (_) {
      if (mounted) showSnack(context, context.t('err_generic'), error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _set() async {
    final me = context.read<SessionCubit>().state.user!;
    final pin = await askPin(context, title: context.t('pin_set'), confirmNew: true);
    if (pin == null) return;
    await _run(() => _auth.setPin(me, pin), 'pin_set_done');
  }

  Future<void> _change() async {
    final me = context.read<SessionCubit>().state.user!;
    final old = await askPin(context, title: context.t('pin_current'));
    if (old == null || !mounted) return;
    final pin = await askPin(context, title: context.t('pin_change'), confirmNew: true);
    if (pin == null) return;
    await _run(() => _auth.changePin(me, old, pin), 'pin_changed_done');
  }

  Future<void> _remove() async {
    final me = context.read<SessionCubit>().state.user!;
    final ok = await confirm(
      context,
      title: context.t('pin_remove_q'),
      message: context.t('pin_remove_msg'),
      danger: true,
      okText: context.t('pin_remove'),
    );
    if (!ok || !mounted) return;
    final pin = await askPin(context, title: context.t('pin_current'));
    if (pin == null) return;
    await _run(() => _auth.removeOwnPin(me, pin), 'pin_removed_done');
  }

  @override
  Widget build(BuildContext context) {
    final me = context.watch<SessionCubit>().state.user;
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: Text(context.t('security'))),
      body: me == null
          ? const LoadingView()
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Constrained(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Card(
                        color: me.hasPin ? const Color(0xFF2E7D6B) : cs.errorContainer,
                        child: ListTile(
                          contentPadding: const EdgeInsets.all(16),
                          leading: Icon(
                            me.hasPin ? Icons.lock_rounded : Icons.lock_open_rounded,
                            size: 34,
                            color: me.hasPin ? Colors.white : cs.onErrorContainer,
                          ),
                          title: Text(
                            context.t(me.hasPin ? 'pin_on' : 'pin_off'),
                            style: TextStyle(
                              fontWeight: FontWeight.w800,
                              color: me.hasPin ? Colors.white : cs.onErrorContainer,
                            ),
                          ),
                          subtitle: Text(
                            context.t(me.hasPin ? 'pin_on_hint' : 'pin_off_hint'),
                            style: TextStyle(
                              color: me.hasPin ? Colors.white70 : cs.onErrorContainer,
                            ),
                          ),
                        ),
                      ),
                      const Gap(16),
                      if (!me.hasPin)
                        FilledButton.icon(
                          icon: const Icon(Icons.lock_rounded),
                          label: Text(context.t('pin_set')),
                          onPressed: _busy ? null : _set,
                        )
                      else ...[
                        OutlinedButton.icon(
                          icon: const Icon(Icons.password_rounded),
                          label: Text(context.t('pin_change')),
                          onPressed: _busy ? null : _change,
                        ),
                        const Gap(8),
                        TextButton.icon(
                          style: TextButton.styleFrom(foregroundColor: cs.error),
                          icon: const Icon(Icons.lock_open_rounded),
                          label: Text(context.t('pin_remove')),
                          onPressed: _busy ? null : _remove,
                        ),
                      ],
                      if (_busy) ...[const Gap(16), const LinearProgressIndicator()],
                      const Gap(20),
                      SectionTitle(context.t('pin_how')),
                      Text(context.t('pin_how_body')),
                    ],
                  ),
                ),
              ],
            ),
    );
  }
}
