import '../firebase/refs.dart';

/// `users/{uid}/todos/{id}` — the person's own to-do list.
class Todo {
  final String id;
  final String title;
  final bool done;
  final DateTime? due;
  final bool remind;
  final DateTime? createdAt;
  const Todo({required this.id, required this.title, this.done = false, this.due, this.remind = false, this.createdAt});

  factory Todo.fromMap(Map<String, dynamic> m, String id) => Todo(
    id: id,
    title: F.str(m['title']),
    done: F.boolean(m['done']),
    due: F.date(m['due']),
    remind: F.boolean(m['remind']),
    createdAt: F.date(m['createdAt']),
  );

  bool get overdue => !done && due != null && due!.isBefore(DateTime.now());

  /// Stable notification id for this item.
  int get notifyId => id.codeUnits.fold(0, (a, b) => (a * 31 + b) % 3000);
}
