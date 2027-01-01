import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../core/l10n/l10n.dart';
import '../../core/models/developer.dart';
import '../../core/router/nav.dart';
import '../../core/services/auth_service.dart';
import '../../core/services/developers_repo.dart';
import '../../core/session/session_cubit.dart';
import '../../core/utils/launch.dart';
import '../../core/widgets/brand.dart';
import '../../core/widgets/celebration.dart';
import '../../core/widgets/image_editor.dart';
import '../../core/widgets/item_actions.dart';
import '../../core/widgets/ui.dart';
import '../common/user_picker.dart';
import 'projects_pages.dart';

const _repo = DevelopersRepo();

/// A contact link: a full URL or "site:username".
class DevLink {
  final IconData icon;
  final String label;
  final String url;
  const DevLink(this.icon, this.label, this.url);

  static const _sites = <String, (IconData, String, String)>{
    'github': (Icons.code_rounded, 'GitHub', 'https://github.com/'),
    'linkedin': (Icons.work_rounded, 'LinkedIn', 'https://www.linkedin.com/in/'),
    'facebook': (Icons.facebook_rounded, 'Facebook', 'https://facebook.com/'),
    'instagram': (Icons.camera_alt_rounded, 'Instagram', 'https://instagram.com/'),
    'x': (Icons.alternate_email_rounded, 'X', 'https://x.com/'),
    'telegram': (Icons.send_rounded, 'Telegram', 'https://t.me/'),
    'youtube': (Icons.play_circle_rounded, 'YouTube', 'https://youtube.com/@'),
    'tiktok': (Icons.music_note_rounded, 'TikTok', 'https://tiktok.com/@'),
  };

  static DevLink? parse(String raw) {
    final v = raw.trim();
    if (v.isEmpty) return null;
    final i = v.indexOf(':');
    if (i > 0 && !v.startsWith('http')) {
      final key = v.substring(0, i).toLowerCase();
      final user = v.substring(i + 1).trim().replaceAll('@', '');
      final site = _sites[key];
      if (site != null && user.isNotEmpty) return DevLink(site.$1, site.$2, '${site.$3}$user');
    }
    final url = v.startsWith('http') ? v : 'https://$v';
    final host = Uri.tryParse(url)?.host ?? v;
    for (final e in _sites.entries) {
      if (host.contains(e.key == 'x' ? 'x.com' : e.key)) return DevLink(e.value.$1, e.value.$2, url);
    }
    return DevLink(Icons.language_rounded, host.replaceFirst('www.', ''), url);
  }
}

/// Public page (also before login).
class DevelopersPage extends StatefulWidget {
  const DevelopersPage({super.key});

  @override
  State<DevelopersPage> createState() => _DevelopersPageState();
}

class _DevelopersPageState extends State<DevelopersPage> {
  late final Future<void> _ready = const AuthService().ensureSession();

  @override
  Widget build(BuildContext context) {
    final me = context.select((SessionCubit c) => c.state.user);
    return Scaffold(
      appBar: AppBar(
        title: Text(context.t('dev_team')),
        actions: [
          if (me?.isPlatformOwner ?? false)
            IconButton(
              tooltip: context.t('dev_manage'),
              icon: const Icon(Icons.edit_rounded),
              onPressed: () => context.open('/developers/manage'),
            ),
          const ShotButton(name: 'dev_team'),
        ],
      ),
      body: FutureBuilder<void>(
        future: _ready,
        builder: (context, f) => f.connectionState != ConnectionState.done
            ? const LoadingView()
            : StreamView<List<Developer>>(
                stream: _repo.watch(),
                builder: (context, list) => ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    Constrained(
                      child: Column(
                        children: [
                          const AmBrandMark(size: 64),
                          const Gap(10),
                          Text(Brand.name, style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
                          const Gap(4),
                          Text(context.t('dev_tap_hint'), textAlign: TextAlign.center),
                          const Gap(16),
                          if (list.isEmpty)
                            const _FlipCard(dev: Developer(id: '', name: Brand.name, role: 'Flutter + Firebase', whatsapp: Brand.phone)),
                          // One block per team (work split).
                          for (final team in {for (final d in list) d.team}) ...[
                            if (team.isNotEmpty || list.any((d) => d.team.isNotEmpty))
                              Padding(
                                padding: const EdgeInsets.only(top: 12, bottom: 8),
                                child: Text(
                                  team.isEmpty ? context.t('dev_team_general') : team,
                                  style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
                                ),
                              ),
                            Wrap(
                              spacing: 12,
                              runSpacing: 12,
                              alignment: WrapAlignment.center,
                              children: [for (final d in list.where((d) => d.team == team)) _FlipCard(dev: d)],
                            ),
                          ],
                          const Gap(24),
                          // Our work: projects with photos, links and contact.
                          const ProjectsStrip(),
                          const Gap(20),
                          const PoweredBy(),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
      ),
    );
  }
}

class _FlipCard extends StatefulWidget {
  final Developer dev;
  const _FlipCard({required this.dev});

  @override
  State<_FlipCard> createState() => _FlipCardState();
}

class _FlipCardState extends State<_FlipCard> {
  bool _back = false;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 260,
    height: 300,
    child: GestureDetector(
      onTap: () => setState(() => _back = !_back),
      child: TweenAnimationBuilder<double>(
        tween: Tween(end: _back ? math.pi : 0),
        duration: const Duration(milliseconds: 450),
        curve: Curves.easeInOut,
        builder: (context, a, _) {
          final showBack = a > math.pi / 2;
          return Transform(
            alignment: Alignment.center,
            transform: Matrix4.identity()
              ..setEntry(3, 2, 0.0012)
              ..rotateY(a),
            child: showBack
                ? Transform(
                    alignment: Alignment.center,
                    transform: Matrix4.identity()..rotateY(math.pi),
                    child: _Back(dev: widget.dev),
                  )
                : _Front(dev: widget.dev),
          );
        },
      ),
    ),
  );
}

Widget _photo(Developer d, double size) {
  final b64 = d.photoB64;
  if (b64 != null && b64.isNotEmpty) {
    try {
      return ClipOval(
        child: Image.memory(base64Decode(b64), width: size, height: size, fit: BoxFit.cover),
      );
    } catch (_) {}
  }
  final initial = d.name.trim().isEmpty ? '?' : d.name.trim().characters.first;
  return Avatar(text: initial, size: size);
}

class _Front extends StatelessWidget {
  final Developer dev;
  const _Front({required this.dev});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Card(
      elevation: 3,
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          children: [
            _photo(dev, 92),
            const Gap(12),
            Text(dev.name, textAlign: TextAlign.center, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
            if (dev.role.isNotEmpty) ...[
              const Gap(4),
              Text(dev.role, textAlign: TextAlign.center, style: TextStyle(color: cs.primary, fontWeight: FontWeight.w600)),
            ],
            const Gap(8),
            Expanded(
              child: Text(
                dev.bio,
                textAlign: TextAlign.center,
                maxLines: 5,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: cs.onSurfaceVariant, fontSize: 13),
              ),
            ),
            Icon(Icons.touch_app_rounded, size: 18, color: cs.outline),
          ],
        ),
      ),
    );
  }
}

class _Back extends StatelessWidget {
  final Developer dev;
  const _Back({required this.dev});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final links = dev.links.map(DevLink.parse).whereType<DevLink>().toList();
    Widget btn(IconData i, String label, VoidCallback onTap) => ListTile(
      dense: true,
      leading: Icon(i, color: cs.onPrimary),
      title: Text(label, style: TextStyle(color: cs.onPrimary), maxLines: 1, overflow: TextOverflow.ellipsis),
      onTap: onTap,
    );
    return Card(
      elevation: 3,
      color: cs.primary,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: ListView(
          children: [
            Center(
              child: Text(dev.name, style: TextStyle(color: cs.onPrimary, fontWeight: FontWeight.w800)),
            ),
            const Gap(6),
            if (dev.whatsapp.isNotEmpty)
              btn(Icons.chat_rounded, context.t('whatsapp'),
                  () => Launch.whatsapp(dev.whatsapp, 'أهلاً فريق تطوير مديونية')),
            if (dev.phone.isNotEmpty) btn(Icons.call_rounded, dev.phone, () => Launch.call(dev.phone)),
            if (dev.email.isNotEmpty)
              btn(Icons.email_rounded, dev.email, () => Launch.email(dev.email)),
            for (final l in links) btn(l.icon, l.label, () => Launch.url(l.url)),
            if (dev.tasks.isNotEmpty) ...[
              const Gap(6),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: Text(context.t('dev_tasks'), style: TextStyle(color: cs.onPrimary, fontWeight: FontWeight.w700)),
              ),
              for (final t in dev.tasks)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
                  child: Text('• $t', style: TextStyle(color: cs.onPrimary, fontSize: 12.5)),
                ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Platform owner: add / edit / hide / delete / reorder team members.
class DevelopersAdminPage extends StatelessWidget {
  const DevelopersAdminPage({super.key});

  @override
  Widget build(BuildContext context) {
    final me = context.select((SessionCubit c) => c.state.user);
    if (!(me?.isPlatformOwner ?? false)) {
      return Scaffold(
        appBar: AppBar(),
        body: EmptyState(icon: Icons.lock_rounded, title: context.t('no_access')),
      );
    }
    return Scaffold(
      appBar: AppBar(
        title: Text(context.t('dev_manage')),
        actions: [
          StreamBuilder<List<Developer>>(
            stream: _repo.watch(includeHidden: true),
            builder: (context, s) => IconButton(
              tooltip: context.t('dev_work_split'),
              icon: const Icon(Icons.account_tree_rounded),
              onPressed: () => _showWorkSplit(context, s.data ?? const []),
            ),
          ),
          const ShotButton(),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'add_dev',
        icon: const Icon(Icons.person_add_alt_1_rounded),
        label: Text(context.t('dev_add')),
        onPressed: () => _showDevEditor(context, null),
      ),
      body: StreamView<List<Developer>>(
        stream: _repo.watch(includeHidden: true),
        builder: (context, list) {
          if (list.isEmpty) {
            return EmptyState(
              icon: Icons.groups_rounded,
              title: context.t('dev_none'),
              message: context.t('dev_none_hint'),
            );
          }
          return Constrained(
            child: ReorderableListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
              onReorderItem: (o, n) {
                final l = [...list];
                l.insert(n, l.removeAt(o));
                _repo.reorder(l);
              },
              children: [
                for (final d in list)
                  ItemActions(
                    key: ValueKey(d.id),
                    shotName: 'developer',
                    copyText: () => [d.name, d.role, d.whatsapp, d.email, ...d.links]
                        .where((e) => e.isNotEmpty)
                        .join('\n'),
                    onEdit: () => _showDevEditor(context, d),
                    onDelete: () async {
                      final ok = await confirm(context, title: context.t('dev_delete_q'), danger: true, okText: context.t('delete'));
                      if (ok) await _repo.delete(d.id);
                    },
                    child: Card(
                      margin: const EdgeInsets.only(bottom: 8),
                      child: ListTile(
                        leading: _photo(d, 42),
                        title: Text(d.name),
                        subtitle: Text([
                          d.role,
                          if (d.team.isNotEmpty) '🏷 ${d.team}',
                          if (d.tasks.isNotEmpty) context.tf('dev_tasks_n', {'n': d.tasks.length}),
                          if (!d.visible) context.t('hidden'),
                        ].where((e) => e.isNotEmpty).join(' · ')),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              tooltip: context.t('dev_copy'),
                              icon: const Icon(Icons.copy_all_rounded),
                              onPressed: () => _showDevEditor(context, d, asCopy: true),
                            ),
                            const Icon(Icons.drag_handle_rounded),
                          ],
                        ),
                        onTap: () => _showDevEditor(context, d),
                      ),
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}

Future<void> _showDevEditor(BuildContext context, Developer? edit, {bool asCopy = false}) =>
    showAppSheet<void>(context, _DevEditor(edit: edit, asCopy: asCopy));

/// Quick "who does what" sheet: every member with their team and tasks,
/// editable inline.
Future<void> _showWorkSplit(BuildContext context, List<Developer> list) => showAppSheet<void>(
  context,
  Padding(
    padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(context.t('dev_work_split'), style: Theme.of(context).textTheme.titleLarge),
        Text(context.t('dev_work_split_hint'), style: const TextStyle(fontSize: 12)),
        const Gap(8),
        for (final team in {for (final d in list) d.team}) ...[
          SectionTitle(team.isEmpty ? context.t('dev_team_general') : team),
          for (final d in list.where((x) => x.team == team))
            ListTile(
              dense: true,
              title: Text(d.name),
              subtitle: Text(d.tasks.isEmpty ? context.t('dev_no_tasks') : d.tasks.join('، ')),
              trailing: const Icon(Icons.edit_rounded, size: 18),
              onTap: () {
                Navigator.pop(context);
                _showDevEditor(context, d);
              },
            ),
        ],
      ],
    ),
  ),
);

class _DevEditor extends StatefulWidget {
  final Developer? edit;
  /// Opens [edit]'s data as a NEW member (quick way to add similar people).
  final bool asCopy;
  const _DevEditor({this.edit, this.asCopy = false});

  @override
  State<_DevEditor> createState() => _DevEditorState();
}

class _DevEditorState extends State<_DevEditor> {
  late final Developer? e = widget.edit;
  bool get _isNew => e == null || widget.asCopy;
  late final _name = TextEditingController(text: e?.name ?? '');
  late final _role = TextEditingController(text: e?.role ?? '');
  late final _bio = TextEditingController(text: e?.bio ?? '');
  late final _wa = TextEditingController(text: e?.whatsapp ?? '');
  late final _phone = TextEditingController(text: e?.phone ?? '');
  late final _email = TextEditingController(text: e?.email ?? '');
  late final _links = TextEditingController(text: (e?.links ?? const []).join('\n'));
  late final _team = TextEditingController(text: e?.team ?? '');
  late final _tasks = TextEditingController(text: (e?.tasks ?? const []).join('\n'));
  late String? _photo = e?.photoB64;
  late bool _visible = e?.visible ?? true;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    for (final c in [_name, _role, _bio, _wa, _phone, _email, _links, _team, _tasks]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _pickPhoto() async {
    final bytes = await pickAndEditPhoto(context, outputSize: 360);
    if (bytes == null || !mounted) return;
    if (bytes.length > 600 * 1024) {
      setState(() => _error = context.t('dev_photo_big'));
      return;
    }
    setState(() => _photo = base64Encode(bytes));
  }

  /// Re-open the current photo in the editor (crop / zoom / rotate again).
  Future<void> _editPhoto() async {
    final cur = _photo;
    if (cur == null) return;
    final bytes = await showImageEditor(context, base64Decode(cur), outputSize: 360);
    if (bytes == null || !mounted) return;
    setState(() => _photo = base64Encode(bytes));
  }

  Future<void> _save() async {
    if (_name.text.trim().isEmpty) {
      setState(() => _error = context.t('v_required'));
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await _repo.save(Developer(
        id: _isNew ? '' : e!.id,
        name: _name.text,
        role: _role.text,
        bio: _bio.text,
        whatsapp: _wa.text,
        phone: _phone.text,
        email: _email.text,
        links: _links.text.split('\n'),
        photoB64: _photo,
        order: _isNew ? 999 : e!.order,
        visible: _visible,
        team: _team.text,
        tasks: _tasks.text.split('\n'),
      ));
      if (!mounted) return;
      if (_isNew) {
        celebrate(context, context.tf('celebrate_new_dev', {'name': _name.text.trim()}), icon: Icons.groups_rounded);
      }
      Navigator.pop(context);
    } catch (_) {
      if (mounted) setState(() => _error = context.t('err_generic'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _f(TextEditingController c, String label, {bool ltr = false, int lines = 1, String? hint}) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: TextField(
      controller: c,
      minLines: lines,
      maxLines: lines == 1 ? 1 : lines + 2,
      textDirection: ltr ? TextDirection.ltr : null,
      decoration: InputDecoration(labelText: label, helperText: hint, helperMaxLines: 3),
    ),
  );

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
    child: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            context.t(widget.asCopy ? 'dev_copy_title' : (e == null ? 'dev_add' : 'edit')),
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const Gap(8),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton.icon(
              icon: const Icon(Icons.person_search_rounded),
              label: Text(context.t('dev_from_users')),
              onPressed: () async {
                final u = await pickExistingUser(context, title: context.t('dev_from_users'));
                if (u == null) return;
                setState(() {
                  _name.text = u.displayName;
                  if (u.phoneNumber.isNotEmpty) _phone.text = u.phoneNumber;
                  _wa.text = u.whatsapp.isNotEmpty ? u.whatsapp : u.phoneNumber;
                  if (u.email.isNotEmpty) _email.text = u.email;
                  if (u.bio.isNotEmpty && _bio.text.isEmpty) _bio.text = u.bio;
                  if (u.job.isNotEmpty && _role.text.isEmpty) _role.text = u.job;
                });
              },
            ),
          ),
          const Gap(4),
          Row(
            children: [
              _photo == null
                  ? const Avatar(text: '?', size: 64)
                  : ClipOval(child: Image.memory(base64Decode(_photo!), width: 64, height: 64, fit: BoxFit.cover)),
              const Gap(12),
              OutlinedButton.icon(
                icon: const Icon(Icons.photo_rounded),
                label: Text(context.t('dev_photo')),
                onPressed: _pickPhoto,
              ),
              if (_photo != null)
                IconButton(
                  tooltip: context.t('img_edit_title'),
                  icon: const Icon(Icons.crop_rounded),
                  onPressed: _editPhoto,
                ),
              if (_photo != null)
                IconButton(
                  tooltip: context.t('delete'),
                  icon: const Icon(Icons.close_rounded),
                  onPressed: () => setState(() => _photo = null),
                ),
            ],
          ),
          const Gap(12),
          _f(_name, context.t('full_name')),
          _f(_role, context.t('dev_role')),
          _f(_team, context.t('dev_team_field'), hint: context.t('dev_team_field_hint')),
          _f(_tasks, context.t('dev_tasks'), lines: 2, hint: context.t('dev_tasks_hint')),
          _f(_bio, context.t('bio'), lines: 2),
          _f(_wa, context.t('whatsapp'), ltr: true, hint: context.t('dev_wa_hint')),
          _f(_phone, context.t('phone'), ltr: true),
          _f(_email, context.t('email'), ltr: true),
          _f(_links, context.t('dev_links'), ltr: true, lines: 3, hint: context.t('dev_links_hint')),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: _visible,
            onChanged: (v) => setState(() => _visible = v),
            title: Text(context.t('dev_visible')),
          ),
          FormErrorBanner(_error),
          FilledButton(onPressed: _busy ? null : _save, child: Text(context.t('save'))),
        ],
      ),
    ),
  );
}
