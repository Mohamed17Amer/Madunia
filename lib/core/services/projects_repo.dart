import 'package:cloud_firestore/cloud_firestore.dart';

import '../firebase/fast.dart';
import '../firebase/refs.dart';
import '../models/team_project.dart';

/// Our works (`portfolio_projects`), shared with the portfolio website.
class ProjectsRepo {
  const ProjectsRepo();

  CollectionReference<Map<String, dynamic>> get _col => Refs.db.collection('portfolio_projects');

  Stream<List<TeamProject>> watch({bool includeHidden = false}) => _col.snapshots().map((s) {
    final list = s.docs.map((d) => TeamProject.fromMap(d.data(), d.id)).where((p) => includeHidden || p.visible).toList();
    list.sort((a, b) => a.order.compareTo(b.order));
    return list;
  });

  Future<void> save(TeamProject p) async {
    final ref = p.id.isEmpty ? _col.doc() : _col.doc(p.id);
    await Fast.commit(ref.set(p.toMap(), SetOptions(merge: true)));
  }

  Future<void> delete(String id) => Fast.commit(_col.doc(id).delete());

  Future<void> reorder(List<TeamProject> ordered) async {
    final b = Refs.db.batch();
    for (var i = 0; i < ordered.length; i++) {
      b.update(_col.doc(ordered[i].id), {'order': i});
    }
    await Fast.commit(b.commit());
  }
}
