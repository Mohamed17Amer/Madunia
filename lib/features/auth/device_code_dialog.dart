import 'package:flutter/material.dart';

import '../../core/l10n/l10n.dart';
import '../../core/models/app_user.dart';
import '../../core/services/auth_service.dart';
import '../../core/utils/launch.dart';
import '../../core/widgets/ui.dart';

/// Makes a one-time code (30 min) that lets [target] open the app on a new
/// phone, and shows it with copy / WhatsApp buttons.
Future<void> showDeviceCode(BuildContext context, AppUser target) async {
  String code;
  try {
    code = await const AuthService().issueDeviceCode(target);
  } on PinError catch (e) {
    if (context.mounted) showSnack(context, context.t(e.key), error: true);
    return;
  } on ServerMissing {
    if (context.mounted) showSnack(context, context.t('device_code_unavailable'), error: true);
    return;
  } catch (_) {
    if (context.mounted) showSnack(context, context.t('err_generic'), error: true);
    return;
  }
  if (!context.mounted || code.isEmpty) return;
  final msg = context.tf('device_code_wa', {'name': target.displayName, 'user': target.uniqueName, 'code': code});
  await showDialog<void>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(context.tf('device_code_for', {'name': target.displayName})),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SelectableText(
            code,
            textDirection: TextDirection.ltr,
            style: Theme.of(context).textTheme.displaySmall?.copyWith(letterSpacing: 6, fontWeight: FontWeight.bold),
          ),
          const Gap(8),
          Text(context.t('device_code_valid'), textAlign: TextAlign.center),
        ],
      ),
      actions: [
        TextButton.icon(
          icon: const Icon(Icons.copy_rounded),
          label: Text(context.t('copy')),
          onPressed: () => Launch.copy(code),
        ),
        TextButton.icon(
          icon: const Icon(Icons.chat_rounded),
          label: const Text('WhatsApp'),
          onPressed: () => target.phoneNumber.isEmpty ? Launch.whatsappShare(msg) : Launch.whatsapp(target.phoneNumber, msg),
        ),
        FilledButton(onPressed: () => Navigator.pop(c), child: Text(context.t('ok'))),
      ],
    ),
  );
}
