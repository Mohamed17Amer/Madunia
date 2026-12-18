import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';

/// Writes and reads that never freeze the screen on a weak network.
///
/// Firestore keeps every write on the device at once and uploads it when it
/// can, but `await write` waits for the SERVER. These helpers wait a moment
/// for the server and then carry on — the data is already saved locally and
/// will sync by itself (the net-status banner shows pending uploads).
class Fast {
  Fast._();

  /// How long to wait for the server before carrying on.
  static const write = Duration(milliseconds: 2500);
  static const read = Duration(milliseconds: 3000);

  /// Waits up to [write] for the server; true if it confirmed in time.
  static Future<bool> commit(Future<void> f) async {
    try {
      await f.timeout(write);
      return true;
    } catch (_) {
      // TimeoutException: still queued on the phone; other errors: not saved
      return false;
    }
  }

  /// Fire-and-forget (logs, counters): never awaited, errors ignored.
  static void bg(Future<void> f) => unawaited(f.catchError((_) {}));

  /// Server first, then the device cache if the server is slow / offline.
  static Future<QuerySnapshot<Map<String, dynamic>>> query(Query<Map<String, dynamic>> q) async {
    try {
      return await q.get().timeout(read);
    } catch (_) {
      return q.get(const GetOptions(source: Source.cache));
    }
  }

  static Future<DocumentSnapshot<Map<String, dynamic>>> doc(DocumentReference<Map<String, dynamic>> ref) async {
    try {
      return await ref.get().timeout(read);
    } catch (_) {
      return ref.get(const GetOptions(source: Source.cache));
    }
  }
}
