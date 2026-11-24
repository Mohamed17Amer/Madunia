import 'package:cloud_firestore/cloud_firestore.dart';

import '../firebase/refs.dart';
import '../models/developer.dart';

/// Development team shown on the "Development team" page.
class DevelopersRepo {
  const DevelopersRepo();

  Stream<List<Developer>> watch({bool includeHidden = false}) =>
      Refs.developersCol().snapshots().map((s) {
        final list = s.docs
            .map((d) => Developer.fromMap(d.data(), d.id))
            .where((d) => includeHidden || d.visible)
            .toList();
        list.sort((a, b) {
          final o = a.order.compareTo(b.order);
          return o != 0 ? o : a.name.compareTo(b.name);
        });
        return list;
      });

  Future<void> save(Developer d) async {
    final data = {...d.toMap(), 'updatedAt': FieldValue.serverTimestamp()};
    if (d.id.isEmpty) {
      await Refs.developersCol().add({...data, 'createdAt': FieldValue.serverTimestamp()});
    } else {
      await Refs.developersCol().doc(d.id).set(data, SetOptions(merge: true));
    }
  }

  Future<void> delete(String id) => Refs.developersCol().doc(id).delete();

  /// Saves the new order (0..n-1) after a drag.
  Future<void> reorder(List<Developer> ordered) async {
    final batch = Refs.db.batch();
    for (var i = 0; i < ordered.length; i++) {
      batch.update(Refs.developersCol().doc(ordered[i].id), {'order': i});
    }
    await batch.commit();
  }
}
