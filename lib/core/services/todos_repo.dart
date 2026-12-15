import 'package:cloud_firestore/cloud_firestore.dart';

import '../firebase/refs.dart';
import '../models/todo.dart';

class TodosRepo {
  const TodosRepo();

  CollectionReference<Map<String, dynamic>> _col(String uid) => Refs.user(uid).collection('todos');

  Stream<List<Todo>> watch(String uid) => _col(uid).snapshots().map((s) => s.docs.map((d) => Todo.fromMap(d.data(), d.id)).toList());

  Future<String> save(String uid, {String? id, required String title, DateTime? due, bool remind = false}) async {
    final ref = id == null ? _col(uid).doc() : _col(uid).doc(id);
    await ref.set({
      'title': title.trim(),
      'due': due == null ? null : Timestamp.fromDate(due),
      'remind': remind && due != null,
      if (id == null) 'createdAt': FieldValue.serverTimestamp(),
      if (id == null) 'done': false,
    }, SetOptions(merge: true));
    return ref.id;
  }

  Future<void> setDone(String uid, String id, bool done) => _col(uid).doc(id).update({'done': done});
  Future<void> delete(String uid, String id) => _col(uid).doc(id).delete();
}
