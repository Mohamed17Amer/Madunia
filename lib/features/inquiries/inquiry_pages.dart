import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/l10n/l10n.dart';
import '../../core/models/app_user.dart';
import '../../core/models/inquiry.dart';
import '../../core/router/nav.dart';
import '../../core/services/inquiries_repo.dart';
import '../../core/utils/dates.dart';
import '../../core/widgets/item_actions.dart';
import '../../core/widgets/ui.dart';
import '../common/apt_loader.dart';

const _repo = InquiriesRepo();

String inquiryTopicLabel(BuildContext c, String t) => switch (t) {
  InquiryTopic.bill => c.t('iqt_bill'),
  InquiryTopic.maintenance => c.t('iqt_maintenance'),
  InquiryTopic.payment => c.t('iqt_payment'),
  _ => c.t('iqt_general'),
};

IconData inquiryTopicIcon(String t) => switch (t) {
  InquiryTopic.bill => Icons.receipt_long_rounded,
  InquiryTopic.maintenance => Icons.build_rounded,
  InquiryTopic.payment => Icons.payments_rounded,
  _ => Icons.help_outline_rounded,
};

String inquiryStatusLabel(BuildContext c, String s) => switch (s) {
  InquiryStatus.answered => c.t('iq_answered'),
  InquiryStatus.closed => c.t('iq_closed'),
  _ => c.t('iq_open'),
};

Color inquiryStatusColor(ColorScheme cs, String s) => switch (s) {
  InquiryStatus.answered => const Color(0xFF2E7D6B),
  InquiryStatus.closed => cs.outline,
  _ => const Color(0xFFD28A1E),
};

/// New question. With [refId] it is linked to a bill line / maintenance request.
Future<void> showNewInquirySheet(
  BuildContext context, {
  required String aptId,
  required AppUser me,
  String? managerId,
  String topic = InquiryTopic.general,
  String? refId,
  String refTitle = '',
}) => showAppSheet<void>(
  context,
  _NewInquiry(
    parent: context,
    aptId: aptId,
    me: me,
    managerId: managerId,
    topic: topic,
    refId: refId,
    refTitle: refTitle,
  ),
);

class _NewInquiry extends StatefulWidget {
  final BuildContext parent;
  final String aptId;
  final AppUser me;
  final String? managerId;
  final String topic;
  final String? refId;
  final String refTitle;
  const _NewInquiry({
    required this.parent,
    required this.aptId,
    required this.me,
    required this.managerId,
    required this.topic,
    required this.refId,
    required this.refTitle,
  });

  @override
  State<_NewInquiry> createState() => _NewInquiryState();
}

class _NewInquiryState extends State<_NewInquiry> {
  late String _topic = widget.topic;
  late final _subject = TextEditingController(text: widget.refTitle);
  final _text = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _subject.dispose();
    _text.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    if (_subject.text.trim().isEmpty || _text.text.trim().isEmpty) {
      setState(() => _error = context.t('iq_fill'));
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final id = await _repo.create(
        apartmentId: widget.aptId,
        by: widget.me,
        topic: _topic,
        subject: _subject.text,
        text: _text.text,
        refId: widget.refId,
        refTitle: widget.refTitle,
        managerId: widget.managerId,
      );
      if (!mounted) return;
      Navigator.pop(context);
      if (widget.parent.mounted) {
        showSnack(widget.parent, widget.parent.t('iq_sent'));
        widget.parent.push('/apt/${widget.aptId}/inquiry/$id');
      }
    } catch (_) {
      if (mounted) setState(() => _error = context.t('err_generic'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(context.t('iq_new'), style: Theme.of(context).textTheme.titleLarge),
        const Gap(12),
        if (widget.refId == null) ...[
          ChoiceRow<String>(
            values: InquiryTopic.all,
            selected: _topic,
            label: (t) => inquiryTopicLabel(context, t),
            icon: inquiryTopicIcon,
            onChanged: (t) => setState(() => _topic = t),
          ),
          const Gap(12),
        ] else
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Row(
              children: [
                Icon(inquiryTopicIcon(_topic), size: 18),
                const Gap(6),
                Expanded(child: Text('${inquiryTopicLabel(context, _topic)}: ${widget.refTitle}')),
              ],
            ),
          ),
        TextField(
          controller: _subject,
          autofocus: widget.refTitle.isEmpty,
          textInputAction: TextInputAction.next,
          decoration: InputDecoration(labelText: context.t('iq_subject')),
        ),
        const Gap(10),
        TextField(
          controller: _text,
          minLines: 3,
          maxLines: 6,
          decoration: InputDecoration(labelText: context.t('iq_question')),
        ),
        const Gap(12),
        FormErrorBanner(_error),
        FilledButton.icon(
          icon: const Icon(Icons.send_rounded),
          label: Text(context.t('send')),
          onPressed: _busy ? null : _send,
        ),
      ],
    ),
  );
}

/// List: the manager sees all questions of the apartment, a resident sees theirs.
class InquiriesPage extends StatelessWidget {
  final String aptId;
  const InquiriesPage({super.key, required this.aptId});

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(context.t('inquiries')), actions: const [ShotButton()]),
    body: AptLoader(aptId: aptId, builder: (context, d) => _List(data: d)),
  );
}

class _List extends StatefulWidget {
  final AptData data;
  const _List({required this.data});

  @override
  State<_List> createState() => _ListState();
}

class _ListState extends State<_List> {
  late final _stream = _repo.watch(
    widget.data.apt.id,
    userId: widget.data.canManage ? null : widget.data.me.id,
  );
  bool _openOnly = false;

  @override
  Widget build(BuildContext context) {
    final d = widget.data;
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'new_inquiry',
        icon: const Icon(Icons.add_comment_rounded),
        label: Text(context.t('iq_new')),
        onPressed: () => showNewInquirySheet(
          context,
          aptId: d.apt.id,
          me: d.me,
          managerId: d.apt.managerId,
        ),
      ),
      body: StreamView<List<Inquiry>>(
        stream: _stream,
        builder: (context, all) {
          final list = _openOnly ? all.where((i) => !i.isClosed).toList() : all;
          final waiting = all.where((i) => i.isOpen).length;
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
            children: [
              Constrained(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            d.canManage
                                ? context.tf('iq_waiting_n', {'n': waiting})
                                : context.t('iq_mine'),
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                        ),
                        FilterChip(
                          label: Text(context.t('iq_hide_closed')),
                          selected: _openOnly,
                          onSelected: (v) => setState(() => _openOnly = v),
                        ),
                      ],
                    ),
                    const Gap(10),
                    if (list.isEmpty)
                      EmptyState(
                        icon: Icons.forum_outlined,
                        title: context.t('iq_none'),
                        message: context.t('iq_none_hint'),
                      ),
                    for (final i in list)
                      ItemActions(
                        shotName: 'inquiry',
                        copyText: () => [
                          '${inquiryTopicLabel(context, i.topic)}: ${i.subject}',
                          for (final m in i.messages) '${m.byName}: ${m.text}',
                        ].join('\n'),
                        child: Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: Card(
                            child: ListTile(
                              leading: CircleAvatar(child: Icon(inquiryTopicIcon(i.topic), size: 20)),
                              title: Text(i.subject, maxLines: 1, overflow: TextOverflow.ellipsis),
                              subtitle: Text(
                                [
                                  if (d.canManage) i.userName,
                                  i.lastText,
                                ].where((e) => e.isNotEmpty).join(' · '),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                              trailing: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  Pill(inquiryStatusLabel(context, i.status), color: inquiryStatusColor(cs, i.status)),
                                  const Gap(4),
                                  Text(
                                    Dates.relative(i.updatedAt ?? i.createdAt, ar: context.isAr),
                                    style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
                                  ),
                                ],
                              ),
                              onTap: () => context.open('/apt/${d.apt.id}/inquiry/${i.id}'),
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

/// The conversation of one question.
class InquiryDetailPage extends StatelessWidget {
  final String aptId;
  final String inquiryId;
  const InquiryDetailPage({super.key, required this.aptId, required this.inquiryId});

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(context.t('inquiry')), actions: const [ShotButton()]),
    body: AptLoader(
      aptId: aptId,
      builder: (context, d) => StreamBuilder<Inquiry?>(
        stream: _repo.watchOne(aptId, inquiryId),
        builder: (context, snap) {
          if (snap.connectionState == ConnectionState.waiting && !snap.hasData) {
            return const LoadingView();
          }
          final i = snap.data;
          if (i == null) return EmptyState(icon: Icons.search_off_rounded, title: context.t('not_found'));
          if (!d.canManage && i.userId != d.me.id) {
            return EmptyState(icon: Icons.lock_rounded, title: context.t('no_access'));
          }
          return _Thread(data: d, inquiry: i);
        },
      ),
    ),
  );
}

class _Thread extends StatefulWidget {
  final AptData data;
  final Inquiry inquiry;
  const _Thread({required this.data, required this.inquiry});

  @override
  State<_Thread> createState() => _ThreadState();
}

class _ThreadState extends State<_Thread> {
  final _ctrl = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final text = _ctrl.text.trim();
    if (text.isEmpty) return;
    setState(() => _busy = true);
    try {
      await _repo.reply(
        apartmentId: widget.data.apt.id,
        inquiry: widget.inquiry,
        by: widget.data.me,
        text: text,
        asManager: widget.data.canManage && widget.inquiry.userId != widget.data.me.id,
        managerId: widget.data.apt.managerId,
      );
      _ctrl.clear();
    } catch (_) {
      if (mounted) showSnack(context, context.t('err_generic'), error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _toggleClosed() async {
    final i = widget.inquiry;
    await _repo.setStatus(
      apartmentId: widget.data.apt.id,
      inquiry: i,
      by: widget.data.me,
      status: i.isClosed ? InquiryStatus.open : InquiryStatus.closed,
    );
  }

  void _openRef() {
    final i = widget.inquiry;
    final apt = widget.data.apt.id;
    if (i.topic == InquiryTopic.maintenance && i.refId != null) {
      context.open('/apt/$apt/maintenance/${i.refId}');
    } else if (i.topic == InquiryTopic.bill || i.topic == InquiryTopic.payment) {
      context.open('/apt/$apt/resident/${i.userId}');
    }
  }

  @override
  Widget build(BuildContext context) {
    final i = widget.inquiry;
    final d = widget.data;
    final cs = Theme.of(context).colorScheme;
    final mine = i.userId == d.me.id;
    return Column(
      children: [
        Material(
          color: cs.surfaceContainerHighest,
          child: ListTile(
            leading: Icon(inquiryTopicIcon(i.topic)),
            title: Text(i.subject, style: const TextStyle(fontWeight: FontWeight.w700)),
            subtitle: Text([
              inquiryTopicLabel(context, i.topic),
              if (i.refTitle.isNotEmpty) i.refTitle,
              if (d.canManage) i.userName,
            ].join(' · ')),
            trailing: Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 4,
              children: [
                Pill(inquiryStatusLabel(context, i.status), color: inquiryStatusColor(cs, i.status)),
                if (i.refId != null || i.topic == InquiryTopic.bill)
                  IconButton(
                    tooltip: context.t('iq_open_ref'),
                    icon: const Icon(Icons.open_in_new_rounded),
                    onPressed: _openRef,
                  ),
                if (d.canManage || mine)
                  IconButton(
                    tooltip: context.t(i.isClosed ? 'iq_reopen' : 'iq_close'),
                    icon: Icon(i.isClosed ? Icons.lock_open_rounded : Icons.check_circle_outline_rounded),
                    onPressed: _toggleClosed,
                  ),
              ],
            ),
          ),
        ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              for (final m in i.messages)
                Align(
                  alignment: m.byId == d.me.id
                      ? AlignmentDirectional.centerEnd
                      : AlignmentDirectional.centerStart,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 520),
                    child: ItemActions(
                      shotName: 'reply',
                      copyText: () => m.text,
                      child: Container(
                        margin: const EdgeInsets.only(bottom: 8),
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: m.fromManager ? cs.primaryContainer : cs.surfaceContainerHigh,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${m.byName}${m.fromManager ? ' · ${context.t('role_manager')}' : ''}',
                              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                            ),
                            const Gap(4),
                            SelectableText(m.text),
                            const Gap(4),
                            Text(
                              Dates.dayTime(m.at),
                              style: TextStyle(fontSize: 10.5, color: cs.onSurfaceVariant),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        if (!i.isClosed)
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 10),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _ctrl,
                      minLines: 1,
                      maxLines: 4,
                      autofocus: true,
                      textInputAction: TextInputAction.send,
                      onSubmitted: (_) => _send(),
                      decoration: InputDecoration(hintText: context.t('iq_reply_hint')),
                    ),
                  ),
                  const Gap(8),
                  IconButton.filled(
                    tooltip: context.t('send'),
                    icon: _busy
                        ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                        : const Icon(Icons.send_rounded),
                    onPressed: _busy ? null : _send,
                  ),
                ],
              ),
            ),
          )
        else
          Padding(
            padding: const EdgeInsets.all(12),
            child: Text(context.t('iq_closed_hint'), style: TextStyle(color: cs.onSurfaceVariant)),
          ),
      ],
    );
  }
}
