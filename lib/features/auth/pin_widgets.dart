import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/face/face_service.dart';
import '../../core/l10n/l10n.dart';
import '../../core/services/auth_service.dart';
import '../../core/services/biometric_service.dart';
import '../../core/session/session_cubit.dart';
import '../../core/widgets/ui.dart';
import 'face_login.dart';

/// Asks for a PIN (4-8 digits). With [confirmNew] it asks twice.
Future<String?> askPin(
  BuildContext context, {
  required String title,
  String? error,
  bool confirmNew = false,
}) {
  return showDialog<String>(
    context: context,
    builder: (c) => _PinDialog(title: title, error: error, confirmNew: confirmNew),
  );
}

class _PinDialog extends StatefulWidget {
  final String title;
  final String? error;
  final bool confirmNew;
  const _PinDialog({required this.title, this.error, this.confirmNew = false});

  @override
  State<_PinDialog> createState() => _PinDialogState();
}

class _PinDialogState extends State<_PinDialog> {
  final _a = TextEditingController();
  final _b = TextEditingController();
  late String? _error = widget.error;
  bool _show = false;

  @override
  void dispose() {
    _a.dispose();
    _b.dispose();
    super.dispose();
  }

  void _ok() {
    final pin = _a.text.trim();
    if (!AuthService.validPin(pin)) {
      setState(() => _error = context.t('err_pin_format'));
      return;
    }
    if (widget.confirmNew && pin != _b.text.trim()) {
      setState(() => _error = context.t('err_pin_mismatch'));
      return;
    }
    Navigator.pop(context, pin);
  }

  Widget _field(TextEditingController c, String label, {bool last = false}) => TextField(
    controller: c,
    autofocus: c == _a,
    obscureText: !_show,
    keyboardType: TextInputType.number,
    textDirection: TextDirection.ltr,
    textAlign: TextAlign.center,
    maxLength: AuthService.maxPin,
    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
    textInputAction: last ? TextInputAction.done : TextInputAction.next,
    onSubmitted: last ? (_) => _ok() : null,
    style: const TextStyle(fontSize: 22, letterSpacing: 8, fontWeight: FontWeight.w700),
    decoration: InputDecoration(labelText: label, counterText: ''),
  );

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.title),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        FormErrorBanner(_error),
        _field(_a, context.t(widget.confirmNew ? 'pin_new' : 'pin'), last: !widget.confirmNew),
        if (widget.confirmNew) ...[
          const Gap(10),
          _field(_b, context.t('pin_confirm'), last: true),
        ],
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton.icon(
            icon: Icon(_show ? Icons.visibility_off_rounded : Icons.visibility_rounded, size: 18),
            label: Text(context.t(_show ? 'hide' : 'show')),
            onPressed: () => setState(() => _show = !_show),
          ),
        ),
        Text(
          context.t('pin_rules'),
          style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant),
        ),
      ],
    ),
    actions: [
      TextButton(onPressed: () => Navigator.pop(context), child: Text(context.t('cancel'))),
      FilledButton(onPressed: _ok, child: Text(context.t('ok'))),
    ],
  );
}

/// Runs a login / switch attempt. When the account needs a PIN it tries face
/// login first (if turned on for that account on this device), then asks for
/// the PIN as many times as needed.
/// Returns `LoginResult.fail('pin_cancelled')` if the user closes the dialog.
Future<LoginResult> attemptWithPin(
  BuildContext context, {
  required String accountName,
  required Future<LoginResult> Function(String? pin, String? code) attempt,
}) async {
  const bio = BiometricService();
  var r = await attempt(null, null);
  String? lastPin;
  var triedFace = false;
  var triedCam = false;
  while (r.needsPin || r.needsCode) {
    if (!context.mounted) return r;
    if (r.needsCode) {
      // New device for an account without PIN: the manager's 6-digit code.
      final code = await askPin(
        context,
        title: context.tf('device_code_for', {'name': accountName}),
        error: context.t(r.errorKey == 'need_device_code' ? 'device_code_hint' : r.errorKey!),
      );
      if (code == null) return const LoginResult.fail('pin_cancelled');
      r = await attempt(lastPin, code);
      continue;
    }
    final uid = r.userId;
    if (!triedFace && uid != null && await bio.isEnabledFor(uid)) {
      triedFace = true;
      if (!context.mounted) return r;
      final saved = await bio.unlockPin(uid, context.tf('face_reason', {'name': accountName}));
      if (saved != null) {
        lastPin = saved;
        r = await attempt(saved, null);
        // The PIN was changed or reset elsewhere: forget the saved one.
        if (r.errorKey == 'err_pin_wrong') {
          await bio.disable(uid);
          r = LoginResult.fail('need_pin', userId: uid);
        }
        continue;
      }
    }
    // Camera face login (CS Gawda style), if set up on this phone.
    if (!triedCam && uid != null && await const FaceService().isEnrolled(uid)) {
      triedCam = true;
      final saved = await const FaceService().savedPin(uid);
      if (saved != null && context.mounted && await verifyFace(context, uid)) {
        lastPin = saved;
        r = await attempt(saved, null);
        continue;
      }
    }
    if (!context.mounted) return r;
    final pin = await askPin(
      context,
      title: context.tf('pin_for', {'name': accountName}),
      error: r.errorKey == 'err_pin_wrong' ? context.t('err_pin_wrong') : null,
    );
    if (pin == null) return const LoginResult.fail('pin_cancelled');
    lastPin = pin;
    r = await attempt(pin, null);
  }
  return r;
}
