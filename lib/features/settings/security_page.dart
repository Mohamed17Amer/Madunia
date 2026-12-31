import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../core/face/face_service.dart';
import '../../core/l10n/l10n.dart';
import '../../core/services/auth_service.dart';
import '../../core/services/biometric_service.dart';
import '../../core/session/session_cubit.dart';
import '../../core/widgets/item_actions.dart';
import '../../core/widgets/ui.dart';
import '../auth/device_code_dialog.dart';
import '../auth/face_login.dart';
import '../auth/pin_widgets.dart';

/// Turn the PIN on / change it / remove it for the signed-in account.
class SecurityPage extends StatefulWidget {
  const SecurityPage({super.key});

  @override
  State<SecurityPage> createState() => _SecurityPageState();
}

class _SecurityPageState extends State<SecurityPage> {
  static const _auth = AuthService();
  static const _bio = BiometricService();
  bool _busy = false;
  bool _bioAvailable = false;
  bool _bioHasFace = false;
  bool _bioOn = false;
  bool _camOn = false;
  static const _face = FaceService();

  @override
  void initState() {
    super.initState();
    _loadBio();
  }

  Future<void> _loadBio() async {
    final me = context.read<SessionCubit>().state.user;
    final available = await _bio.isAvailable();
    final face = available && await _bio.hasFace();
    final on = me != null && await _bio.isEnabledFor(me.id);
    final cam = me != null && await _face.isEnrolled(me.id);
    if (mounted) {
      setState(() {
        _bioAvailable = available;
        _bioHasFace = face;
        _bioOn = on;
        _camOn = cam;
      });
    }
  }

  Future<void> _toggleBio(bool on) async {
    final me = context.read<SessionCubit>().state.user!;
    if (!on) {
      await _bio.disable(me.id);
      if (mounted) setState(() => _bioOn = false);
      return;
    }
    final pin = await askPin(context, title: context.t('pin_current'));
    if (pin == null || !mounted) return;
    final reason = context.t('face_enable_reason');
    final okMsg = context.t('face_on_done');
    final failMsg = context.t('face_failed');
    setState(() => _busy = true);
    try {
      await _auth.checkPin(me, pin);
      final ok = await _bio.enable(me.id, pin, reason);
      if (!mounted) return;
      setState(() => _bioOn = ok);
      showSnack(context, ok ? okMsg : failMsg, error: !ok);
    } on PinError catch (e) {
      if (mounted) showSnack(context, e.code.isEmpty ? context.t(e.key) : '${context.t(e.key)} [${e.code}]', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Camera face login (CS Gawda style): 5 shots to enrol.
  Future<void> _toggleCam(bool on) async {
    final me = context.read<SessionCubit>().state.user!;
    if (!on) {
      await _face.disable(me.id);
      if (mounted) {
        setState(() => _camOn = false);
        showSnack(context, context.t('face_cam_off'));
      }
      return;
    }
    String? pin;
    if (me.hasPin) {
      pin = await askPin(context, title: context.t('pin_current'));
      if (pin == null || !mounted) return;
      try {
        await _auth.checkPin(me, pin);
      } on PinError catch (e) {
        if (mounted) showSnack(context, e.code.isEmpty ? context.t(e.key) : '${context.t(e.key)} [${e.code}]', error: true);
        return;
      }
    }
    if (!mounted) return;
    final emb = await captureFace(context, shots: 5);
    if (emb == null || !mounted) return;
    await _face.enroll(me.id, emb, pin: pin);
    if (!mounted) return;
    setState(() => _camOn = true);
    showSnack(context, context.t('face_cam_on'));
  }

  Future<void> _run(Future<void> Function() job, String okKey) async {
    setState(() => _busy = true);
    try {
      await job();
      if (mounted) showSnack(context, context.t(okKey));
    } on PinError catch (e) {
      if (mounted) showSnack(context, e.code.isEmpty ? context.t(e.key) : '${context.t(e.key)} [${e.code}]', error: true);
    } catch (_) {
      if (mounted) showSnack(context, context.t('err_generic'), error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _resetOtherDevices() async {
    final me = context.read<SessionCubit>().state.user!;
    final ok = await confirm(
      context,
      title: context.t('devices_reset_others_q'),
      message: context.t('devices_reset_others_msg'),
      okText: context.t('devices_reset_others'),
    );
    if (!ok || !mounted) return;
    await _run(() => _auth.resetDevices(me), 'devices_reset_done');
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
    await _run(() async {
      await _auth.changePin(me, old, pin);
      await _bio.updatePinIfEnabled(me.id, pin);
      await _face.updatePinIfEnrolled(me.id, pin);
    }, 'pin_changed_done');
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
    await _run(() async {
      await _auth.removeOwnPin(me, pin);
      await _bio.disable(me.id);
      if (mounted) setState(() => _bioOn = false);
    }, 'pin_removed_done');
  }

  @override
  Widget build(BuildContext context) {
    final me = context.watch<SessionCubit>().state.user;
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: Text(context.t('security')), actions: const [ShotButton()]),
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
                      const Gap(16),
                      Card(
                        child: SwitchListTile(
                          secondary: Icon(_bioHasFace ? Icons.face_rounded : Icons.fingerprint_rounded),
                          title: Text(context.t('face_login')),
                          subtitle: Text(context.t(
                            !_bioAvailable
                                ? 'face_unavailable'
                                : (me.hasPin ? 'face_login_hint' : 'face_needs_pin'),
                          )),
                          value: _bioOn,
                          onChanged: (_bioAvailable && me.hasPin && !_busy) ? _toggleBio : null,
                        ),
                      ),
                      if (_face.supported) ...[
                        const Gap(8),
                        Card(
                          child: SwitchListTile(
                            secondary: const Icon(Icons.face_retouching_natural_rounded),
                            title: Text(context.t('face_cam_enroll')),
                            subtitle: Text(context.t('face_cam_enroll_hint')),
                            value: _camOn,
                            onChanged: _busy ? null : _toggleCam,
                          ),
                        ),
                      ],
                      const Gap(20),
                      SectionTitle(context.t('devices_title')),
                      Text(context.t(me.hasPin ? 'devices_hint_pin' : 'devices_hint')),
                      const Gap(8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          OutlinedButton.icon(
                            icon: const Icon(Icons.phonelink_lock_rounded),
                            label: Text(context.t('device_code_new')),
                            onPressed: _busy ? null : () => showDeviceCode(context, me),
                          ),
                          OutlinedButton.icon(
                            icon: const Icon(Icons.phonelink_erase_rounded),
                            label: Text(context.t('devices_reset_others')),
                            onPressed: _busy ? null : _resetOtherDevices,
                          ),
                        ],
                      ),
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
