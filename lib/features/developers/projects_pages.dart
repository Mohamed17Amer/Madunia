import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/l10n/l10n.dart';
import '../../core/models/team_project.dart';
import '../../core/router/nav.dart';
import '../../core/services/projects_repo.dart';
import '../../core/session/session_cubit.dart';
import '../../core/utils/launch.dart';
import '../../core/widgets/item_actions.dart';
import '../../core/widgets/ui.dart';
import 'developers_pages.dart' show DevLink;

const _repo = ProjectsRepo();

String _title(BuildContext c, TeamProject p) => !c.isAr && p.titleEn.isNotEmpty ? p.titleEn : p.title;
String _desc(BuildContext c, TeamProject p) => !c.isAr && p.descEn.isNotEmpty ? p.descEn : p.desc;

Widget _img(String b64, {BoxFit fit = BoxFit.cover}) {
  if (b64.isEmpty) return const SizedBox.shrink();
  try {
    return Image.memory(base64Decode(b64.contains(',') ? b64.split(',').last : b64), fit: fit, gaplessPlayback: true);
  } catch (_) {
    return const SizedBox.shrink();
  }
}

/// Strip on the team page: our latest works.
class ProjectsStrip extends StatelessWidget {
  const ProjectsStrip({super.key});

  @override
  Widget build(BuildContext context) {
    final me = context.select((SessionCubit c) => c.state.user);
    final canEdit = me?.isPlatformOwner ?? false;
    return StreamBuilder<List<TeamProject>>(
      stream: _repo.watch(),
      builder: (context, snap) {
        final list = snap.data ?? const <TeamProject>[];
        if (list.isEmpty && !canEdit) return const SizedBox.shrink();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(context.t('our_work'), style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
                ),
                TextButton(onPressed: () => context.open('/developers/projects'), child: Text(context.t('see_all'))),
              ],
            ),
            SizedBox(
              height: 210,
              child: list.isEmpty
                  ? Center(
                      child: FilledButton.tonalIcon(
                        icon: const Icon(Icons.add_rounded),
                        label: Text(context.t('project_add')),
                        onPressed: () => showProjectEditor(context, null),
                      ),
                    )
                  : ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: list.length,
                      separatorBuilder: (_, _) => const SizedBox(width: 10),
                      itemBuilder: (context, i) => SizedBox(width: 230, child: _ProjectCard(p: list[i])),
                    ),
            ),
          ],
        );
      },
    );
  }
}

class _ProjectCard extends StatelessWidget {
  final TeamProject p;
  const _ProjectCard({required this.p});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => ProjectDetailsPage(project: p))),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AspectRatio(
              aspectRatio: 16 / 9,
              child: p.cover.isEmpty
                  ? Container(
                      decoration: BoxDecoration(gradient: LinearGradient(colors: [cs.primaryContainer, cs.tertiaryContainer])),
                      alignment: Alignment.center,
                      child: Text(_title(context, p).characters.firstOrNull ?? '?', style: const TextStyle(fontSize: 42, fontWeight: FontWeight.w900)),
                    )
                  : _img(p.cover),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(_title(context, p), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w800)),
                  Text(_desc(context, p), maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// All our works (grid) — and for the platform owner: add / edit / order.
class ProjectsPage extends StatelessWidget {
  const ProjectsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final me = context.select((SessionCubit c) => c.state.user);
    final canEdit = me?.isPlatformOwner ?? false;
    return Scaffold(
      appBar: AppBar(title: Text(context.t('our_work')), actions: const [ShotButton(name: 'our_work')]),
      floatingActionButton: canEdit
          ? FloatingActionButton.extended(
              icon: const Icon(Icons.add_rounded),
              label: Text(context.t('project_add')),
              onPressed: () => showProjectEditor(context, null),
            )
          : null,
      body: StreamView<List<TeamProject>>(
        stream: _repo.watch(includeHidden: canEdit),
        builder: (context, list) {
          if (list.isEmpty) return EmptyState(icon: Icons.work_outline_rounded, title: context.t('projects_empty'));
          if (canEdit) {
            return ReorderableListView.builder(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
              itemCount: list.length,
              onReorder: (a, b) {
                final l = [...list];
                final it = l.removeAt(a);
                l.insert(b > a ? b - 1 : b, it);
                _repo.reorder(l);
              },
              itemBuilder: (context, i) {
                final p = list[i];
                return Card(
                  key: ValueKey(p.id),
                  child: ListTile(
                    leading: SizedBox(width: 64, height: 40, child: ClipRRect(borderRadius: BorderRadius.circular(8), child: _img(p.cover))),
                    title: Text(_title(context, p)),
                    subtitle: Text(p.visible ? p.tech.join(' · ') : context.t('hidden')),
                    trailing: IconButton(icon: const Icon(Icons.edit_rounded), onPressed: () => showProjectEditor(context, p)),
                    onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => ProjectDetailsPage(project: p))),
                  ),
                );
              },
            );
          }
          return GridView.builder(
            padding: const EdgeInsets.all(16),
            gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(maxCrossAxisExtent: 320, mainAxisExtent: 230, crossAxisSpacing: 10, mainAxisSpacing: 10),
            itemCount: list.length,
            itemBuilder: (context, i) => _ProjectCard(p: list[i]),
          );
        },
      ),
    );
  }
}

class ProjectDetailsPage extends StatefulWidget {
  final TeamProject project;
  const ProjectDetailsPage({super.key, required this.project});

  @override
  State<ProjectDetailsPage> createState() => _ProjectDetailsPageState();
}

class _ProjectDetailsPageState extends State<ProjectDetailsPage> {
  int _page = 0;

  @override
  Widget build(BuildContext context) {
    final p = widget.project;
    final cs = Theme.of(context).colorScheme;
    final links = [if (p.link.isNotEmpty) p.link, ...p.links].map(DevLink.parse).whereType<DevLink>().toList();
    return Scaffold(
      appBar: AppBar(title: Text(_title(context, p)), actions: const [ShotButton(name: 'project')]),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          if (p.images.isNotEmpty) ...[
            AspectRatio(
              aspectRatio: 16 / 10,
              child: PageView.builder(
                itemCount: p.images.length,
                onPageChanged: (i) => setState(() => _page = i),
                itemBuilder: (_, i) => GestureDetector(
                  onTap: () => showDialog<void>(
                    context: context,
                    builder: (_) => Dialog(child: InteractiveViewer(child: _img(p.images[i], fit: BoxFit.contain))),
                  ),
                  child: _img(p.images[i]),
                ),
              ),
            ),
            if (p.images.length > 1)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    for (var i = 0; i < p.images.length; i++)
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 200),
                        margin: const EdgeInsets.symmetric(horizontal: 3),
                        width: i == _page ? 18 : 7,
                        height: 7,
                        decoration: BoxDecoration(color: i == _page ? cs.primary : cs.outlineVariant, borderRadius: BorderRadius.circular(4)),
                      ),
                  ],
                ),
              ),
          ],
          Constrained(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(_title(context, p), style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800)),
                  const Gap(8),
                  if (_desc(context, p).isNotEmpty) Text(_desc(context, p), style: const TextStyle(height: 1.6)),
                  if (p.tech.isNotEmpty) ...[
                    const Gap(12),
                    Wrap(spacing: 6, runSpacing: 6, children: [for (final t in p.tech) Chip(label: Text(t), visualDensity: VisualDensity.compact)]),
                  ],
                  if (links.isNotEmpty) ...[
                    SectionTitle(context.t('links')),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final l in links)
                          OutlinedButton.icon(icon: Icon(l.icon), label: Text(l.label), onPressed: () => Launch.url(l.url)),
                      ],
                    ),
                  ],
                  if (p.whatsapp.isNotEmpty || p.phone.isNotEmpty || p.email.isNotEmpty) ...[
                    SectionTitle(context.t('contact')),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        if (p.whatsapp.isNotEmpty)
                          FilledButton.icon(
                            icon: const Icon(Icons.chat_rounded),
                            label: const Text('WhatsApp'),
                            onPressed: () => Launch.whatsapp(p.whatsapp, context.tf('project_wa_msg', {'p': _title(context, p)})),
                          ),
                        if (p.phone.isNotEmpty) OutlinedButton.icon(icon: const Icon(Icons.call_rounded), label: Text(context.t('call')), onPressed: () => Launch.call(p.phone)),
                        if (p.email.isNotEmpty) OutlinedButton.icon(icon: const Icon(Icons.email_rounded), label: const Text('Email'), onPressed: () => Launch.email(p.email)),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------

Future<void> showProjectEditor(BuildContext context, TeamProject? p) =>
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => _ProjectEditor(edit: p), fullscreenDialog: true));

class _ProjectEditor extends StatefulWidget {
  final TeamProject? edit;
  const _ProjectEditor({this.edit});

  @override
  State<_ProjectEditor> createState() => _ProjectEditorState();
}

class _ProjectEditorState extends State<_ProjectEditor> {
  static const _maxImages = 4;
  static const _maxBytes = 820 * 1024; // a Firestore document holds 1 MB
  late final e = widget.edit;
  late final _title = TextEditingController(text: e?.title ?? '');
  late final _titleEn = TextEditingController(text: e?.titleEn ?? '');
  late final _desc = TextEditingController(text: e?.desc ?? '');
  late final _descEn = TextEditingController(text: e?.descEn ?? '');
  late final _tech = TextEditingController(text: e?.tech.join(', ') ?? '');
  late final _link = TextEditingController(text: e?.link ?? '');
  late final _links = TextEditingController(text: e?.links.join('\n') ?? '');
  late final _wa = TextEditingController(text: e?.whatsapp ?? '');
  late final _phone = TextEditingController(text: e?.phone ?? '');
  late final _email = TextEditingController(text: e?.email ?? '');
  late final List<String> _images = [...?e?.images];
  late bool _visible = e?.visible ?? true;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    for (final c in [_title, _titleEn, _desc, _descEn, _tech, _link, _links, _wa, _phone, _email]) {
      c.dispose();
    }
    super.dispose();
  }

  int get _size => _images.fold(0, (s, i) => s + i.length);

  Future<void> _addImages() async {
    final left = _maxImages - _images.length;
    final picked = await ImagePicker().pickMultiImage(maxWidth: 900, maxHeight: 900, imageQuality: 62, limit: left >= 2 ? left : null);
    for (final x in picked) {
      if (_images.length >= _maxImages) break;
      final Uint8List bytes = await x.readAsBytes();
      final b64 = base64Encode(bytes);
      if (_size + b64.length > _maxBytes) {
        if (mounted) setState(() => _error = context.t('project_images_big'));
        break;
      }
      setState(() => _images.add(b64));
    }
  }

  List<String> _split(String s, {bool lines = false}) =>
      s.split(lines ? RegExp(r'\n') : RegExp(r'[,،\n]')).map((x) => x.trim()).where((x) => x.isNotEmpty).toList();

  Future<void> _save() async {
    if (_title.text.trim().isEmpty) {
      setState(() => _error = context.t('v_required'));
      return;
    }
    setState(() => _busy = true);
    await _repo.save(TeamProject(
      id: e?.id ?? '',
      title: _title.text,
      titleEn: _titleEn.text,
      desc: _desc.text,
      descEn: _descEn.text,
      tech: _split(_tech.text),
      link: _link.text,
      links: _split(_links.text, lines: true),
      images: _images,
      whatsapp: _wa.text,
      phone: _phone.text,
      email: _email.text,
      order: e?.order ?? DateTime.now().millisecondsSinceEpoch ~/ 1000,
      visible: _visible,
    ));
    if (mounted) Navigator.pop(context);
  }

  Widget _f(TextEditingController c, String label, {int lines = 1, bool ltr = false, String? hint, TextInputType? type}) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: TextField(
      controller: c,
      maxLines: lines,
      minLines: 1,
      keyboardType: type,
      textDirection: ltr ? TextDirection.ltr : null,
      decoration: InputDecoration(labelText: label, helperText: hint),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: Text(context.t(e == null ? 'project_add' : 'project_edit')),
        actions: [
          if (e != null)
            IconButton(
              icon: Icon(Icons.delete_outline_rounded, color: cs.error),
              onPressed: () async {
                final ok = await confirm(context, title: context.t('delete'), danger: true, okText: context.t('delete'));
                if (!ok) return;
                await _repo.delete(e!.id);
                if (context.mounted) Navigator.pop(context);
              },
            ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
          child: FilledButton(onPressed: _busy ? null : _save, child: Text(context.t('save'))),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Constrained(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(context.t('project_images'), style: const TextStyle(fontWeight: FontWeight.w700)),
                const Gap(6),
                SizedBox(
                  height: 96,
                  child: ReorderableListView(
                    scrollDirection: Axis.horizontal,
                    onReorder: (a, b) => setState(() {
                      final it = _images.removeAt(a);
                      _images.insert(b > a ? b - 1 : b, it);
                    }),
                    footer: _images.length >= _maxImages
                        ? null
                        : Padding(
                            padding: const EdgeInsets.all(4),
                            child: OutlinedButton(
                              style: OutlinedButton.styleFrom(fixedSize: const Size(120, 88)),
                              onPressed: _addImages,
                              child: const Icon(Icons.add_photo_alternate_rounded),
                            ),
                          ),
                    children: [
                      for (var i = 0; i < _images.length; i++)
                        Padding(
                          key: ValueKey('img$i${_images[i].length}'),
                          padding: const EdgeInsets.all(4),
                          child: Stack(
                            children: [
                              ClipRRect(borderRadius: BorderRadius.circular(10), child: SizedBox(width: 140, height: 88, child: _img(_images[i]))),
                              if (i == 0)
                                Positioned(
                                  bottom: 4,
                                  left: 4,
                                  child: Pill(context.t('cover'), color: cs.primary),
                                ),
                              Positioned(
                                top: 0,
                                right: 0,
                                child: IconButton.filledTonal(
                                  visualDensity: VisualDensity.compact,
                                  icon: const Icon(Icons.close_rounded, size: 16),
                                  onPressed: () => setState(() => _images.removeAt(i)),
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
                Text(context.t('project_images_hint'), style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
                const Gap(12),
                _f(_title, context.t('project_name')),
                _f(_titleEn, context.t('project_name_en')),
                _f(_desc, context.t('project_desc'), lines: 4),
                _f(_descEn, context.t('project_desc_en'), lines: 4),
                _f(_tech, context.t('project_tech'), hint: 'Flutter, Firebase, .NET'),
                _f(_link, context.t('project_link'), ltr: true, type: TextInputType.url),
                _f(_links, context.t('project_links'), lines: 3, ltr: true, hint: context.t('dev_links_hint')),
                SectionTitle(context.t('contact')),
                _f(_wa, 'WhatsApp', ltr: true, type: TextInputType.phone),
                _f(_phone, context.t('phone'), ltr: true, type: TextInputType.phone),
                _f(_email, 'Email', ltr: true, type: TextInputType.emailAddress),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: _visible,
                  onChanged: (v) => setState(() => _visible = v),
                  title: Text(context.t('project_visible')),
                  subtitle: Text(context.t('project_visible_hint')),
                ),
                FormErrorBanner(_error),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
