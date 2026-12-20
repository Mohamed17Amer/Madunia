import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../core/l10n/l10n.dart';
import '../../core/models/todo.dart';
import '../../core/notify/local_notifier.dart';
import '../../core/services/todos_repo.dart';
import '../../core/session/session_cubit.dart';
import '../../core/utils/arabic.dart';
import '../../core/utils/dates.dart';
import '../../core/widgets/ui.dart';

const _repo = TodosRepo();

/// Personal to-do list with optional reminders on the phone.
class TodoPage extends StatefulWidget {
  const TodoPage({super.key});

  @override
  State<TodoPage> createState() => _TodoPageState();
}

class _TodoPageState extends State<TodoPage> {
  String _f = 'open'; // open | done | all
  String _q = '';

  Future<void> _remind(Todo t) async {
    final n = LocalNotifier.instance;
    final title = context.t('todo_reminder');
    await n.cancel(NotifyIds.todo + t.notifyId);
    if (t.remind && !t.done && t.due != null) {
      await n.requestPermission();
      await n.schedule(NotifyIds.todo + t.notifyId, t.due!, title, t.title, channel: NotifyChannel.todo);
    }
  }

  Future<void> _edit(String uid, {Todo? t}) async {
    final title = TextEditingController(text: t?.title ?? '');
    DateTime? due = t?.due;
    var remind = t?.remind ?? false;
    final ok = await showAppSheet<bool>(
      context,
      StatefulBuilder(
        builder: (context, set) => Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: title,
                autofocus: true,
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => Navigator.pop(context, true),
                decoration: InputDecoration(labelText: context.t('todo_what')),
              ),
              const Gap(8),
              OutlinedButton.icon(
                icon: const Icon(Icons.event_rounded),
                label: Text(due == null ? context.t('todo_no_due') : Dates.dayTime(due)),
                onPressed: () async {
                  final d = await showDatePicker(context: context, firstDate: DateTime(2020), lastDate: DateTime(2100), initialDate: due ?? DateTime.now());
                  if (d == null || !context.mounted) return;
                  final tm = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(due ?? DateTime.now().add(const Duration(hours: 1))));
                  set(() => due = DateTime(d.year, d.month, d.day, tm?.hour ?? 9, tm?.minute ?? 0));
                },
              ),
              if (due != null)
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: remind,
                  onChanged: (v) => set(() => remind = v),
                  title: Text(context.t('todo_remind')),
                ),
              const Gap(8),
              FilledButton(onPressed: () => Navigator.pop(context, true), child: Text(context.t('save'))),
            ],
          ),
        ),
      ),
      scroll: true,
    );
    if (ok != true || title.text.trim().isEmpty) return;
    final id = await _repo.save(uid, id: t?.id, title: title.text, due: due, remind: remind);
    if (mounted) await _remind(Todo(id: id, title: title.text.trim(), due: due, remind: remind && due != null));
  }

  @override
  Widget build(BuildContext context) {
    final me = context.select((SessionCubit c) => c.state.user);
    if (me == null) return const Scaffold(body: LoadingView());
    return Scaffold(
      appBar: AppBar(title: Text(context.t('todo_title'))),
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'add_todo',
        icon: const Icon(Icons.add_task_rounded),
        label: Text(context.t('todo_add')),
        onPressed: () => _edit(me.id),
      ),
      body: StreamBuilder<List<Todo>>(
        stream: _repo.watch(me.id),
        builder: (context, s) {
          final q = Arabic.normalize(_q);
          final list = (s.data ?? const <Todo>[]).where((t) {
            if (_f == 'open' && t.done) return false;
            if (_f == 'done' && !t.done) return false;
            return q.isEmpty || Arabic.normalize(t.title).contains(q);
          }).toList()
            ..sort((a, b) {
              if (a.done != b.done) return a.done ? 1 : -1;
              return (a.due ?? DateTime(2100)).compareTo(b.due ?? DateTime(2100));
            });
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
            children: [
              Constrained(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    TextField(
                      decoration: InputDecoration(prefixIcon: const Icon(Icons.search_rounded), hintText: context.t('search')),
                      onChanged: (v) => setState(() => _q = v),
                    ),
                    const Gap(6),
                    ChoiceRow<String>(
                      values: const ['open', 'done', 'all'],
                      selected: _f,
                      label: (v) => context.t('todo_f_$v'),
                      onChanged: (v) => setState(() => _f = v),
                    ),
                    const Gap(6),
                    if (s.hasData && list.isEmpty) EmptyState(icon: Icons.checklist_rounded, title: context.t('todo_none')),
                    for (final t in list)
                      Card(
                        child: ListTile(
                          leading: Checkbox(
                            value: t.done,
                            onChanged: (v) async {
                              await _repo.setDone(me.id, t.id, v == true);
                              await LocalNotifier.instance.cancel(NotifyIds.todo + t.notifyId);
                            },
                          ),
                          title: Text(t.title, style: TextStyle(decoration: t.done ? TextDecoration.lineThrough : null)),
                          subtitle: t.due == null
                              ? null
                              : Text(
                                  '${t.remind ? '⏰ ' : ''}${Dates.dayTime(t.due)}',
                                  style: TextStyle(color: t.overdue ? Theme.of(context).colorScheme.error : null),
                                ),
                          onTap: () => _edit(me.id, t: t),
                          trailing: IconButton(
                            tooltip: context.t('delete'),
                            icon: const Icon(Icons.delete_outline_rounded),
                            onPressed: () async {
                              await LocalNotifier.instance.cancel(NotifyIds.todo + t.notifyId);
                              await _repo.delete(me.id, t.id);
                            },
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
