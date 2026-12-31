import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/firebase/refs.dart';
import '../../core/l10n/l10n.dart';
import '../../core/l10n/labels.dart';
import '../../core/models/app_user.dart';
import '../../core/models/inquiry.dart';
import '../../core/models/records.dart';
import '../../core/router/nav.dart';
import '../../core/services/ledger_repo.dart';
import '../../core/services/maintenance_repo.dart';
import '../../core/utils/dates.dart';
import '../../core/utils/money.dart';
import '../../core/widgets/attachments.dart';
import '../../core/widgets/item_actions.dart';
import '../../core/widgets/ui.dart';
import '../common/apt_loader.dart';
import '../inquiries/inquiry_pages.dart';

const _repo = MaintenanceRepo();

/// List of maintenance requests of an apartment.
class MaintenanceListPage extends StatelessWidget {
  final String aptId;
  final bool embedded;
  const MaintenanceListPage({super.key, required this.aptId, this.embedded = false});

  @override
  Widget build(BuildContext context) {
    final body = AptLoader(aptId: aptId, builder: (context, d) => _List(data: d));
    if (embedded) return body;
    return Scaffold(appBar: AppBar(title: Text(context.t('maintenance')), actions: const [ShotButton()]), body: body);
  }
}

class _List extends StatefulWidget {
  final AptData data;
  const _List({required this.data});

  @override
  State<_List> createState() => _ListState();
}

class _ListState extends State<_List> {
  late final _stream = _repo.watch(widget.data.apt.id);
  bool _openOnly = true;
  bool _mineOnly = false;

  @override
  Widget build(BuildContext context) {
    final d = widget.data;
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'new_maint',
        icon: const Icon(Icons.add_rounded),
        label: Text(context.t('new_request')),
        onPressed: d.readOnly ? null : () => showMaintenanceEditor(context, d),
      ),
      body: StreamView<List<MaintenanceRequest>>(
        stream: _stream,
        builder: (context, all) {
          final list = all.where((m) {
            if (_openOnly && m.isClosed) return false;
            if (_mineOnly && m.createdById != d.me.id) return false;
            return true;
          }).toList();
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
            children: [
              Constrained(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Wrap(
                      spacing: 8,
                      children: [
                        FilterChip(
                          label: Text(context.t('open_only')),
                          selected: _openOnly,
                          onSelected: (v) => setState(() => _openOnly = v),
                        ),
                        FilterChip(
                          label: Text(context.t('mine_only')),
                          selected: _mineOnly,
                          onSelected: (v) => setState(() => _mineOnly = v),
                        ),
                      ],
                    ),
                    const Gap(10),
                    if (list.isEmpty)
                      EmptyState(
                        icon: Icons.handyman_outlined,
                        title: context.t('no_requests'),
                        message: context.t('no_requests_hint'),
                      ),
                    for (final m in list)
                      ItemActions(
                        shotName: 'maintenance',
                        copyText: () => [
                          m.title,
                          '${Labels.maintenanceStatus(context, m.status)} · ${Labels.priority(context, m.priority)}',
                          if (m.place.isNotEmpty) m.place,
                          if (m.description.isNotEmpty) m.description,
                          if (m.cost > 0) '${context.t('repair_cost')}: ${Money.format(m.cost)}',
                          '${m.createdByName} · ${Dates.day(m.createdAt)}',
                        ].join('\n'),
                        onEdit: d.can(AppPerm.maintenance) || m.createdById == d.me.id
                            ? () => showMaintenanceEditor(context, d, edit: m)
                            : null,
                        child: Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Card(
                          clipBehavior: Clip.antiAlias,
                          child: InkWell(
                            onTap: () => context.open('/apt/${d.apt.id}/maintenance/${m.id}'),
                            child: Padding(
                              padding: const EdgeInsets.all(14),
                              child: Row(
                                children: [
                                  Icon(
                                    m.priority == 'urgent' ? Icons.priority_high_rounded : Icons.build_rounded,
                                    color: Labels.maintenanceColor(cs, m.status),
                                  ),
                                  const Gap(12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(m.title, style: const TextStyle(fontWeight: FontWeight.w700)),
                                        Text(
                                          [
                                            if (m.place.isNotEmpty) m.place,
                                            m.createdByName,
                                            Dates.relative(m.createdAt, ar: context.isAr),
                                          ].join(' · '),
                                          style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                                        ),
                                      ],
                                    ),
                                  ),
                                  Pill(
                                    Labels.maintenanceStatus(context, m.status),
                                    color: Labels.maintenanceColor(cs, m.status),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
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
  }
}

/// New / edit request.
Future<void> showMaintenanceEditor(BuildContext context, AptData d, {MaintenanceRequest? edit}) =>
    showAppSheet<void>(context, _Editor(data: d, edit: edit));

class _Editor extends StatefulWidget {
  final AptData data;
  final MaintenanceRequest? edit;
  const _Editor({required this.data, this.edit});

  @override
  State<_Editor> createState() => _EditorState();
}

class _EditorState extends State<_Editor> {
  final _form = GlobalKey<FormState>();
  late final _title = TextEditingController(text: widget.edit?.title ?? '');
  late final _desc = TextEditingController(text: widget.edit?.description ?? '');
  late final _place = TextEditingController(text: widget.edit?.place ?? '');
  late String _prio = widget.edit?.priority ?? 'normal';
  bool _busy = false;

  @override
  void dispose() {
    _title.dispose();
    _desc.dispose();
    _place.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    setState(() => _busy = true);
    final d = widget.data;
    if (widget.edit == null) {
      final id = await _repo.create(
        apartmentId: d.apt.id,
        actor: d.me,
        title: _title.text,
        description: _desc.text,
        place: _place.text,
        priority: _prio,
        managerId: d.apt.managerId,
      );
      if (!mounted) return;
      final router = GoRouter.of(context);
      Navigator.pop(context);
      router.open('/apt/${d.apt.id}/maintenance/$id');
    } else {
      await _repo.edit(d.apt.id, d.me, widget.edit!.id, {
        'title': _title.text.trim(),
        'description': _desc.text.trim(),
        'place': _place.text.trim(),
        'priority': _prio,
      });
      if (mounted) Navigator.pop(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
      child: Form(
        key: _form,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(context.t(widget.edit == null ? 'new_request' : 'edit'),
                style: Theme.of(context).textTheme.titleLarge),
            const Gap(12),
            TextFormField(
              controller: _title,
              decoration: InputDecoration(
                labelText: context.t('what_broke'),
                prefixIcon: const Icon(Icons.build_rounded),
              ),
              validator: (v) => (v == null || v.trim().isEmpty) ? context.t('v_required') : null,
            ),
            const Gap(10),
            TextFormField(
              controller: _place,
              decoration: InputDecoration(
                labelText: context.t('where'),
                prefixIcon: const Icon(Icons.place_rounded),
              ),
            ),
            const Gap(10),
            TextFormField(
              controller: _desc,
              maxLines: 4,
              decoration: InputDecoration(labelText: context.t('describe_problem')),
            ),
            const Gap(10),
            ChoiceRow<String>(
              values: const ['low', 'normal', 'urgent'],
              selected: _prio,
              label: (p) => Labels.priority(context, p),
              onChanged: (p) => setState(() => _prio = p),
            ),
            if (widget.edit == null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(context.t('photos_after_create'), style: const TextStyle(fontSize: 12)),
              ),
            const Gap(16),
            FilledButton(onPressed: _busy ? null : _save, child: Text(context.t('send'))),
          ],
        ),
      ),
    );
  }
}

/// Request details: timeline, photos, status changes.
class MaintenanceDetailPage extends StatelessWidget {
  final String aptId;
  final String requestId;
  const MaintenanceDetailPage({super.key, required this.aptId, required this.requestId});

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(context.t('request')), actions: const [ShotButton()]),
    body: AptLoader(
      aptId: aptId,
      builder: (context, d) => StreamBuilder<MaintenanceRequest?>(
        stream: _repo.watchOne(aptId, requestId),
        builder: (context, snap) {
          if (snap.connectionState == ConnectionState.waiting) return const LoadingView();
          final r = snap.data;
          if (r == null) return EmptyState(icon: Icons.search_off_rounded, title: context.t('not_found'));
          return _Detail(data: d, req: r);
        },
      ),
    ),
  );
}

class _Detail extends StatelessWidget {
  final AptData data;
  final MaintenanceRequest req;
  const _Detail({required this.data, required this.req});

  Future<void> _changeStatus(BuildContext context, String status) async {
    final mLabel = context.t('maintenance');
    final text = await promptText(
      context,
      title: Labels.maintenanceStatus(context, status),
      label: context.t('comment_optional'),
    );
    if (text == null) return;
    double? cost;
    if (status == MaintenanceStatus.done && context.mounted) {
      final c = await promptText(context, title: context.t('repair_cost'), label: context.t('amount'));
      cost = Money.parse(c);
      if (cost != null && cost > 0 && context.mounted) {
        final add = await confirm(context, title: context.t('cost_to_ledger_q'));
        if (add) {
          await const LedgerRepo().add(data.apt.id, data.me, {
            'type': 'expense',
            'title': '$mLabel: ${req.title}',
            'amount': cost,
            'category': 'maintenance',
            'date': DateTime.now(),
          });
        }
      }
    }
    await _repo.addUpdate(
      apartmentId: data.apt.id,
      actor: data.me,
      req: req,
      status: status,
      text: text,
      cost: cost,
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final mine = req.createdById == data.me.id;
    final doc = Refs.maintenanceCol(data.apt.id).doc(req.id);
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Constrained(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(req.title,
                        style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800)),
                  ),
                  Pill(Labels.maintenanceStatus(context, req.status),
                      color: Labels.maintenanceColor(cs, req.status)),
                ],
              ),
              const Gap(6),
              Text(
                [
                  Labels.priority(context, req.priority),
                  if (req.place.isNotEmpty) req.place,
                  req.createdByName,
                  Dates.dayTime(req.createdAt),
                ].join(' · '),
                style: TextStyle(color: cs.onSurfaceVariant),
              ),
              if (req.description.isNotEmpty) ...[
                const Gap(12),
                Text(req.description),
              ],
              if (req.cost > 0) ...[
                const Gap(8),
                Text('${context.t('repair_cost')}: ${Money.format(req.cost)}',
                    style: const TextStyle(fontWeight: FontWeight.w700)),
              ],
              if (!data.can(AppPerm.maintenance))
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: OutlinedButton.icon(
                    icon: const Icon(Icons.help_outline_rounded),
                    label: Text(context.t('iq_about_request')),
                    onPressed: () => showNewInquirySheet(
                      context,
                      aptId: data.apt.id,
                      me: data.me,
                      managerId: data.apt.managerId,
                      topic: InquiryTopic.maintenance,
                      refId: req.id,
                      refTitle: req.title,
                    ),
                  ),
                ),
              SectionTitle(context.t('photos')),
              AttachmentStrip(
                ownerPath: doc.path,
                ownerDoc: doc,
                actor: data.me,
                canAdd: mine || data.can(AppPerm.maintenance),
                canDelete: data.can(AppPerm.maintenance),
              ),
              if (data.can(AppPerm.maintenance)) ...[
                SectionTitle(context.t('change_status')),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final s in MaintenanceStatus.all)
                      if (s != req.status)
                        OutlinedButton(
                          onPressed: () => _changeStatus(context, s),
                          child: Text(Labels.maintenanceStatus(context, s)),
                        ),
                  ],
                ),
              ],
              SectionTitle(
                context.t('timeline'),
                trailing: TextButton.icon(
                  icon: const Icon(Icons.add_comment_rounded),
                  label: Text(context.t('comment')),
                  onPressed: () async {
                    final t = await promptText(context, title: context.t('comment'), maxLines: 3);
                    if (t == null || t.isEmpty) return;
                    await _repo.addUpdate(
                      apartmentId: data.apt.id,
                      actor: data.me,
                      req: req,
                      status: req.status,
                      text: t,
                    );
                  },
                ),
              ),
              for (final u in req.updates.reversed)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.circle, size: 12, color: Labels.maintenanceColor(cs, u.status)),
                  title: Text(u.text),
                  subtitle: Text('${u.byName} · ${Dates.dayTime(u.at)}'),
                ),
              const Gap(16),
              if (mine || data.can(AppPerm.maintenance))
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        icon: const Icon(Icons.edit_rounded),
                        label: Text(context.t('edit')),
                        onPressed: () => showMaintenanceEditor(context, data, edit: req),
                      ),
                    ),
                    const Gap(8),
                    Expanded(
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(foregroundColor: cs.error),
                        icon: const Icon(Icons.delete_outline_rounded),
                        label: Text(context.t('delete')),
                        onPressed: () async {
                          final ok = await confirm(context,
                              title: context.t('delete_request_q'), danger: true, okText: context.t('delete'));
                          if (!ok) return;
                          await _repo.delete(data.apt.id, data.me, req);
                          if (context.mounted) context.pop();
                        },
                      ),
                    ),
                  ],
                ),
            ],
          ),
        ),
      ],
    );
  }
}
