import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../l10n/l10n.dart';
import '../media/image_editor.dart';
import '../models/app_user.dart';
import '../models/records.dart';
import '../services/attachments_repo.dart';
import 'ui.dart';

class PickedFile {
  final Uint8List bytes;
  final String name;
  final String mime;
  const PickedFile(this.bytes, this.name, this.mime);
}

enum _PickFrom { camera, gallery, file }

String _mimeFor(String name) {
  final ext = name.contains('.') ? name.split('.').last.toLowerCase() : '';
  return switch (ext) {
    'pdf' => 'application/pdf',
    'png' => 'image/png',
    'webp' => 'image/webp',
    'jpg' || 'jpeg' => 'image/jpeg',
    _ => 'application/octet-stream',
  };
}

/// Camera / gallery (compressed on the device) or a file (PDF or image).
/// Photos open in the editor first (crop / rotate / flip / light) unless
/// [edit] is false; closing the editor keeps the original.
Future<PickedFile?> pickPhoto(BuildContext context, {bool edit = true}) async {
  final f = await _pickRaw(context);
  if (f == null || !edit || !f.mime.startsWith('image/') || !context.mounted) return f;
  final out = await editImage(context, f.bytes);
  if (out == null) return f;
  final base = f.name.contains('.') ? f.name.substring(0, f.name.lastIndexOf('.')) : f.name;
  return PickedFile(out, '$base.jpg', 'image/jpeg');
}

Future<PickedFile?> _pickRaw(BuildContext context) async {
  final from = await showAppSheet<_PickFrom>(
    context,
    Padding(
      padding: const EdgeInsets.fromLTRB(8, 0, 8, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (!kIsWeb)
            ListTile(
              leading: const Icon(Icons.photo_camera_rounded),
              title: Text(context.t('camera')),
              onTap: () => Navigator.pop(context, _PickFrom.camera),
            ),
          ListTile(
            leading: const Icon(Icons.photo_library_rounded),
            title: Text(context.t('gallery')),
            onTap: () => Navigator.pop(context, _PickFrom.gallery),
          ),
          ListTile(
            leading: const Icon(Icons.picture_as_pdf_rounded),
            title: Text(context.t('pick_file')),
            subtitle: Text(context.t('pick_file_hint')),
            onTap: () => Navigator.pop(context, _PickFrom.file),
          ),
        ],
      ),
    ),
  );
  if (from == null) return null;
  if (from == _PickFrom.file) {
    final f = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: const ['pdf', 'jpg', 'jpeg', 'png', 'webp'],
    );
    if (f == null) return null;
    final bytes = await f.readAsBytes();
    final name = f.name.isEmpty ? 'file.pdf' : f.name;
    return PickedFile(bytes, name, _mimeFor(name));
  }
  final x = await ImagePicker().pickImage(
    source: from == _PickFrom.camera ? ImageSource.camera : ImageSource.gallery,
    maxWidth: 1600,
    maxHeight: 1600,
    imageQuality: 72,
  );
  if (x == null) return null;
  final bytes = await x.readAsBytes();
  final name = x.name.isEmpty ? 'photo.jpg' : x.name;
  return PickedFile(bytes, name, x.mimeType ?? 'image/jpeg');
}

/// Thumbnails of the files attached to one record + an "add" button.
class AttachmentStrip extends StatefulWidget {
  final String ownerPath;
  final DocumentReference<Map<String, dynamic>>? ownerDoc;
  final AppUser actor;
  final bool canAdd;
  final bool canDelete;

  const AttachmentStrip({
    super.key,
    required this.ownerPath,
    required this.actor,
    this.ownerDoc,
    this.canAdd = true,
    this.canDelete = false,
  });

  @override
  State<AttachmentStrip> createState() => _AttachmentStripState();
}

class _AttachmentStripState extends State<AttachmentStrip> {
  static const _repo = AttachmentsRepo();
  bool _busy = false;
  late final Stream<List<AttachmentMeta>> _stream = _repo.watch(widget.ownerPath);

  Future<void> _add() async {
    final f = await pickPhoto(context);
    if (f == null || !mounted) return;
    setState(() => _busy = true);
    try {
      await _repo.upload(
        ownerPath: widget.ownerPath,
        bytes: f.bytes,
        name: f.name,
        mime: f.mime,
        by: widget.actor,
        ownerDoc: widget.ownerDoc,
      );
      if (mounted) showSnack(context, context.t('uploaded'));
    } on FileTooLarge {
      if (mounted) showSnack(context, context.t('err_file_big'), error: true);
    } catch (_) {
      if (mounted) showSnack(context, context.t('err_generic'), error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return StreamBuilder<List<AttachmentMeta>>(
      stream: _stream,
      builder: (context, snap) {
        final list = snap.data ?? const <AttachmentMeta>[];
        return SizedBox(
          height: 84,
          child: ListView(
            scrollDirection: Axis.horizontal,
            children: [
              if (widget.canAdd)
                Padding(
                  padding: const EdgeInsetsDirectional.only(end: 8),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(14),
                    onTap: _busy ? null : _add,
                    child: Container(
                      width: 84,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: cs.outlineVariant),
                      ),
                      child: _busy
                          ? const Center(
                              child: SizedBox(
                                width: 22,
                                height: 22,
                                child: CircularProgressIndicator(strokeWidth: 2),
                              ),
                            )
                          : Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(Icons.add_a_photo_rounded, color: cs.primary),
                                const Gap(4),
                                Text(context.t('attach'), style: const TextStyle(fontSize: 11)),
                              ],
                            ),
                    ),
                  ),
                ),
              for (final m in list)
                Padding(
                  padding: const EdgeInsetsDirectional.only(end: 8),
                  child: _Thumb(
                    meta: m,
                    onDelete: widget.canDelete || m.uploadedByName == widget.actor.displayName
                        ? () async {
                            final ok = await confirm(
                              context,
                              title: context.t('delete_file_q'),
                              danger: true,
                              okText: context.t('delete'),
                            );
                            if (ok) await _repo.delete(m, ownerDoc: widget.ownerDoc);
                          }
                        : null,
                  ),
                ),
              if (list.isEmpty && !widget.canAdd)
                Center(
                  child: Text(
                    context.t('no_files'),
                    style: TextStyle(color: cs.onSurfaceVariant),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

class _Thumb extends StatelessWidget {
  final AttachmentMeta meta;
  final VoidCallback? onDelete;
  const _Thumb({required this.meta, this.onDelete});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return FutureBuilder<Uint8List>(
      future: const AttachmentsRepo().load(meta),
      builder: (context, snap) {
        final bytes = snap.data;
        return InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: bytes == null
              ? null
              : () => openAttachment(context, meta, bytes, onDelete: onDelete),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(14),
            child: Container(
              width: 84,
              color: cs.surfaceContainerHighest,
              child: bytes == null
                  ? const Center(
                      child: SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    )
                  : meta.isImage
                  ? Image.memory(bytes, fit: BoxFit.cover, gaplessPlayback: true)
                  : Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          meta.mime == 'application/pdf'
                              ? Icons.picture_as_pdf_rounded
                              : Icons.insert_drive_file_rounded,
                          color: cs.error,
                        ),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          child: Text(
                            meta.name,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.center,
                            style: const TextStyle(fontSize: 10),
                          ),
                        ),
                      ],
                    ),
            ),
          ),
        );
      },
    );
  }
}

/// Opens one stored attachment by id (used for payment receipts).
Future<void> openAttachmentById(BuildContext context, String id) async {
  const repo = AttachmentsRepo();
  final meta = await repo.getMeta(id);
  if (meta == null) {
    if (context.mounted) showSnack(context, context.t('no_files'));
    return;
  }
  final bytes = await repo.load(meta);
  if (context.mounted) openAttachment(context, meta, bytes);
}

/// Images open in the viewer; other files (PDF) can be saved / downloaded.
void openAttachment(
  BuildContext context,
  AttachmentMeta meta,
  Uint8List bytes, {
  VoidCallback? onDelete,
}) {
  if (meta.isImage) {
    openImageViewer(context, bytes, meta.name, onDelete: onDelete);
    return;
  }
  showAppSheet<void>(
    context,
    Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.picture_as_pdf_rounded, size: 36),
            title: Text(meta.name, maxLines: 2, overflow: TextOverflow.ellipsis),
            subtitle: Text('${(bytes.length / 1024).toStringAsFixed(0)} KB · ${meta.uploadedByName}'),
          ),
          const Gap(8),
          FilledButton.icon(
            icon: const Icon(Icons.download_rounded),
            label: Text(context.t('save_file')),
            onPressed: () async {
              try {
                final out = await FilePicker.saveFile(
                  dialogTitle: context.t('save_file'),
                  fileName: meta.name,
                  bytes: bytes,
                );
                if (out != null && context.mounted) showSnack(context, context.t('file_saved'));
              } catch (_) {
                if (context.mounted) showSnack(context, context.t('err_generic'), error: true);
              }
            },
          ),
          if (onDelete != null) ...[
            const Gap(8),
            TextButton.icon(
              style: TextButton.styleFrom(foregroundColor: Theme.of(context).colorScheme.error),
              icon: const Icon(Icons.delete_outline_rounded),
              label: Text(context.t('delete')),
              onPressed: () {
                Navigator.pop(context);
                onDelete();
              },
            ),
          ],
        ],
      ),
    ),
  );
}

void openImageViewer(
  BuildContext context,
  Uint8List bytes,
  String title, {
  VoidCallback? onDelete,
}) {
  Navigator.of(context).push(
    MaterialPageRoute<void>(
      fullscreenDialog: true,
      builder: (c) => Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(
          backgroundColor: Colors.black,
          foregroundColor: Colors.white,
          title: Text(title, style: const TextStyle(color: Colors.white, fontSize: 15)),
          actions: [
            if (onDelete != null)
              IconButton(
                icon: const Icon(Icons.delete_outline_rounded),
                onPressed: () {
                  Navigator.pop(c);
                  onDelete();
                },
              ),
          ],
        ),
        body: Center(
          child: InteractiveViewer(
            maxScale: 5,
            child: Image.memory(bytes),
          ),
        ),
      ),
    ),
  );
}
