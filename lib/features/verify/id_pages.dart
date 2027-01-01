import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../core/l10n/l10n.dart';
import '../../core/models/app_user.dart';
import '../../core/router/nav.dart';
import '../../core/services/activity_repo.dart';
import '../../core/services/attachments_repo.dart';
import '../../core/services/notifications_repo.dart';
import '../../core/services/users_repo.dart';
import '../../core/session/session_cubit.dart';
import '../../core/widgets/attachments.dart';
import '../../core/widgets/ui.dart';
import '../chat/chat_media.dart';
import '../common/apt_loader.dart';

/// Egyptian national ID: 14 digits, century 2/3, valid birth date, governorate.
String? validateNationalId(BuildContext context, String v) {
  final s = v.trim();
  if (!RegExp(r'^\d{14}$').hasMatch(s)) return context.t('id_v_14');
  final c = s[0];
  if (c != '2' && c != '3') return context.t('id_v_bad');
  final y = (c == '2' ? 1900 : 2000) + int.parse(s.substring(1, 3));
  final m = int.parse(s.substring(3, 5));
  final d = int.parse(s.substring(5, 7));
  final date = DateTime(y, m, d);
  if (m < 1 || m > 12 || date.month != m || date.day != d || date.isAfter(DateTime.now())) return context.t('id_v_bad');
  final gov = int.parse(s.substring(7, 9));
  const govs = {1, 2, 3, 4, 11, 12, 13, 14, 15, 16, 17, 18, 19, 21, 22, 23, 24, 25, 26, 27, 28, 29, 31, 32, 33, 34, 35, 88};
  if (!govs.contains(gov)) return context.t('id_v_bad');
  return null;
}

String maskId(String id) => id.length < 6 ? id : '${id.substring(0, 2)}••••••••${id.substring(id.length - 4)}';

/// The signed-in person uploads their national ID number + card photos.
class IdCardPage extends StatefulWidget {
  const IdCardPage({super.key});

  @override
  State<IdCardPage> createState() => _IdCardPageState();
}

class _IdCardPageState extends State<IdCardPage> {
  late final AppUser _me = context.read<SessionCubit>().state.user!;
  late final _id = TextEditingController(text: _me.nationalId);
  PickedFile? _front;
  PickedFile? _back;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _id.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final err = validateNationalId(context, _id.text);
    if (err != null) {
      setState(() => _error = err);
      return;
    }
    if (_front == null && _me.idFrontId == null) {
      setState(() => _error = context.t('id_need_front'));
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final owner = 'ids/${_me.id}';
      String? frontId = _me.idFrontId, backId = _me.idBackId;
      if (_front != null) {
        frontId = await const AttachmentsRepo().upload(ownerPath: owner, bytes: _front!.bytes, name: 'id_front.jpg', mime: _front!.mime, by: _me);
      }
      if (_back != null) {
        backId = await const AttachmentsRepo().upload(ownerPath: owner, bytes: _back!.bytes, name: 'id_back.jpg', mime: _back!.mime, by: _me);
      }
      await const UsersRepo().update(_me.id, {
        'nationalId': _id.text.trim(),
        'idFrontId': frontId,
        'idBackId': backId,
        'idStatus': 'pending',
        'idNote': '',
        'idSubmittedAt': FieldValue.serverTimestamp(),
      });
      await const ActivityRepo().log(_me.apartmentId, _me, 'id_submitted', _me.displayName);
      if (!mounted) return;
      showSnack(context, context.t('id_sent'));
      context.pop();
    } on FileTooLarge {
      if (mounted) setState(() => _error = context.t('err_file_big'));
    } catch (_) {
      if (mounted) setState(() => _error = context.t('err_generic'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _side(String label, PickedFile? f, String? existing, ValueChanged<PickedFile> onPick) => Card(
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: () async {
        final x = await pickPhoto(context);
        if (x != null && x.mime.startsWith('image/')) onPick(x);
      },
      child: SizedBox(
        height: 150,
        child: f != null
            ? Image.memory(f.bytes, fit: BoxFit.cover)
            : existing != null
                ? ChatImage(attachmentId: existing)
                : Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [const Icon(Icons.add_a_photo_rounded, size: 36), const Gap(6), Text(label)],
                    ),
                  ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final me = context.watch<SessionCubit>().state.user ?? _me;
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: Text(context.t('id_title'))),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Constrained(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                IdStatusCard(user: me),
                const Gap(12),
                TextField(
                  controller: _id,
                  keyboardType: TextInputType.number,
                  textDirection: TextDirection.ltr,
                  maxLength: 14,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: InputDecoration(labelText: context.t('id_number'), prefixIcon: const Icon(Icons.badge_rounded)),
                ),
                Text(context.t('id_photos'), style: const TextStyle(fontWeight: FontWeight.w700)),
                const Gap(6),
                Row(
                  children: [
                    Expanded(child: _side(context.t('id_front'), _front, me.idFrontId, (f) => setState(() => _front = f))),
                    const Gap(8),
                    Expanded(child: _side(context.t('id_back'), _back, me.idBackId, (f) => setState(() => _back = f))),
                  ],
                ),
                const Gap(8),
                Text(context.t('id_privacy'), style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
                FormErrorBanner(_error),
                const Gap(8),
                FilledButton.icon(
                  icon: const Icon(Icons.send_rounded),
                  label: Text(context.t('id_submit')),
                  onPressed: _busy ? null : _save,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Status line: missing (days left / late), waiting, verified, rejected.
class IdStatusCard extends StatelessWidget {
  final AppUser user;
  final VoidCallback? onTap;
  const IdStatusCard({super.key, required this.user, this.onTap});

  @override
  Widget build(BuildContext context) {
    final (IconData icon, Color color, String text) = switch (user.idStatus) {
      'verified' => (Icons.verified_rounded, Colors.green, context.t('id_verified')),
      'pending' => (Icons.hourglass_top_rounded, Colors.orange, context.t('id_pending')),
      'rejected' => (Icons.error_rounded, Colors.red, '${context.t('id_rejected')}${user.idNote.isEmpty ? '' : ': ${user.idNote}'}'),
      _ => user.idOverdue
          ? (Icons.warning_rounded, Colors.red, context.t('id_overdue'))
          : (Icons.badge_outlined, Colors.blueGrey, context.tf('id_days_left', {'n': user.idDaysLeft < 0 ? 0 : user.idDaysLeft})),
    };
    return Card(
      color: color.withValues(alpha: 0.12),
      child: ListTile(leading: Icon(icon, color: color), title: Text(text), onTap: onTap),
    );
  }
}

/// Manager: confirm / reject the ID cards of the apartment's people.
class IdReviewPage extends StatelessWidget {
  final String aptId;
  const IdReviewPage({super.key, required this.aptId});

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(context.t('id_review'))),
    body: AptLoader(
      aptId: aptId,
      requirePerm: AppPerm.ids,
      builder: (context, d) {
        final people = d.residents.where((r) => r.idRequired || r.idStatus != 'none').toList()
          ..sort((a, b) => _rank(a).compareTo(_rank(b)));
        if (people.isEmpty) return EmptyState(icon: Icons.badge_outlined, title: context.t('id_none'));
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Constrained(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final r in people)
                    Card(
                      child: ExpansionTile(
                        leading: Avatar(text: r.initials, color: r.avatarColor, userId: r.id, photoRev: r.photoRev),
                        title: Text(r.displayName),
                        subtitle: Text(r.nationalId.isEmpty ? context.t('id_status_${r.idStatus}') : '${maskId(r.nationalId)} · ${context.t('id_status_${r.idStatus}')}'),
                        children: [
                          Padding(
                            padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                IdStatusCard(user: r),
                                if (r.nationalId.isNotEmpty) SelectableText(r.nationalId, textDirection: TextDirection.ltr, style: const TextStyle(fontSize: 18, letterSpacing: 2)),
                                Row(
                                  children: [
                                    for (final a in [r.idFrontId, r.idBackId])
                                      if (a != null)
                                        Expanded(
                                          child: Padding(
                                            padding: const EdgeInsets.all(4),
                                            child: GestureDetector(
                                              onTap: () => openAttachmentById(context, a),
                                              child: ClipRRect(borderRadius: BorderRadius.circular(8), child: ChatImage(attachmentId: a, height: 120)),
                                            ),
                                          ),
                                        ),
                                  ],
                                ),
                                if (r.idStatus == 'pending')
                                  Row(
                                    children: [
                                      Expanded(
                                        child: FilledButton.icon(
                                          icon: const Icon(Icons.verified_rounded),
                                          label: Text(context.t('id_confirm')),
                                          onPressed: () => _decide(context, d, r, true),
                                        ),
                                      ),
                                      const Gap(8),
                                      Expanded(
                                        child: OutlinedButton.icon(
                                          icon: const Icon(Icons.close_rounded),
                                          label: Text(context.t('reject')),
                                          onPressed: () => _decide(context, d, r, false),
                                        ),
                                      ),
                                    ],
                                  ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ],
        );
      },
    ),
  );

  static int _rank(AppUser u) => switch (u.idStatus) { 'pending' => 0, 'none' => 1, 'rejected' => 2, _ => 3 };

  Future<void> _decide(BuildContext context, AptData d, AppUser r, bool ok) async {
    String note = '';
    if (!ok) {
      final n = await promptText(context, title: context.t('id_reject_reason'));
      if (n == null) return;
      note = n.trim();
    }
    await const UsersRepo().update(r.id, {
      'idStatus': ok ? 'verified' : 'rejected',
      'idNote': note,
      'idReviewedBy': d.me.displayName,
      'idReviewedAt': FieldValue.serverTimestamp(),
    });
    await const ActivityRepo().log(d.apt.id, d.me, ok ? 'id_verified' : 'id_rejected', r.displayName);
    if (!context.mounted) return;
    await const NotificationsRepo().send(
      userIds: {r.id},
      title: context.t(ok ? 'id_verified' : 'id_rejected'),
      body: note,
      type: 'system',
      apartmentId: d.apt.id,
      from: d.me,
    );
  }
}

/// Shown instead of the app when the ID is more than 10 days late.
class IdGate extends StatelessWidget {
  final AppUser user;
  const IdGate({super.key, required this.user});

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Constrained(
        maxWidth: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.badge_rounded, size: 64),
            const Gap(12),
            Text(context.t('id_gate_title'), textAlign: TextAlign.center, style: Theme.of(context).textTheme.titleLarge),
            const Gap(8),
            Text(context.t('id_gate_msg'), textAlign: TextAlign.center),
            const Gap(16),
            FilledButton.icon(
              icon: const Icon(Icons.upload_rounded),
              label: Text(context.t('id_submit')),
              onPressed: () => context.open('/id-card'),
            ),
          ],
        ),
      ),
    ),
  );
}
