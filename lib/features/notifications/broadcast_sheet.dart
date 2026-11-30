import 'package:flutter/material.dart';

import '../../core/l10n/l10n.dart';
import '../../core/services/attachments_repo.dart';
import '../../core/services/notifications_repo.dart';
import '../../core/widgets/attachments.dart';
import '../../core/widgets/ui.dart';
import '../common/apt_loader.dart';

/// Manager → announcement to all (or some) residents.
Future<void> showBroadcastSheet(BuildContext context, AptData d) =>
    showAppSheet<void>(context, _Broadcast(data: d));

class _Broadcast extends StatefulWidget {
  final AptData data;
  const _Broadcast({required this.data});

  @override
  State<_Broadcast> createState() => _BroadcastState();
}

class _BroadcastState extends State<_Broadcast> {
  final _title = TextEditingController();
  final _body = TextEditingController();
  late final Set<String> _to = widget.data.residents.map((r) => r.id).toSet();
  bool _busy = false;
  final List<PickedFile> _files = [];

  @override
  void dispose() {
    _title.dispose();
    _body.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.data;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(context.t('announce'), style: Theme.of(context).textTheme.titleLarge),
          const Gap(12),
          TextField(
            controller: _title,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(labelText: context.t('title')),
          ),
          const Gap(10),
          TextField(
            controller: _body,
            maxLines: 4,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(labelText: context.t('message')),
          ),
          const Gap(12),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final r in d.residents)
                FilterChip(
                  label: Text(r.displayName),
                  selected: _to.contains(r.id),
                  onSelected: (v) => setState(() => v ? _to.add(r.id) : _to.remove(r.id)),
                ),
            ],
          ),
          const Gap(10),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final f in _files)
                InputChip(
                  avatar: Icon(f.mime.startsWith('image/') ? Icons.image_rounded : Icons.picture_as_pdf_rounded, size: 18),
                  label: Text(f.name, overflow: TextOverflow.ellipsis),
                  onDeleted: () => setState(() => _files.remove(f)),
                ),
              ActionChip(
                avatar: const Icon(Icons.attach_file_rounded, size: 18),
                label: Text(context.t('attach')),
                onPressed: () async {
                  final f = await pickPhoto(context);
                  if (f != null) setState(() => _files.add(f));
                },
              ),
            ],
          ),
          const Gap(16),
          FilledButton.icon(
            icon: const Icon(Icons.send_rounded),
            label: Text(context.tf('send_to_n', {'n': _to.length})),
            onPressed: _busy || _to.isEmpty || (_title.text.trim().isEmpty && _body.text.trim().isEmpty)
                ? null
                : () async {
                    setState(() => _busy = true);
                    final m = ScaffoldMessenger.of(context);
                    final sent = context.t('sent');
                    final defaultTitle = context.t('announce');
                    String? filesPath;
                    if (_files.isNotEmpty) {
                      filesPath = 'announcements/${d.apt.id}/${DateTime.now().millisecondsSinceEpoch}';
                      for (final f in _files) {
                        try {
                          await const AttachmentsRepo().upload(
                            ownerPath: filesPath,
                            bytes: f.bytes,
                            name: f.name,
                            mime: f.mime,
                            by: d.me,
                          );
                        } catch (_) {}
                      }
                    }
                    await const NotificationsRepo().send(
                      userIds: _to,
                      title: _title.text.trim().isEmpty ? defaultTitle : _title.text.trim(),
                      body: _body.text.trim(),
                      type: 'announcement',
                      apartmentId: d.apt.id,
                      from: d.me,
                      filesPath: filesPath,
                    );
                    if (!context.mounted) return;
                    Navigator.pop(context);
                    m.showSnackBar(SnackBar(content: Text(sent)));
                  },
          ),
        ],
      ),
    );
  }
}
