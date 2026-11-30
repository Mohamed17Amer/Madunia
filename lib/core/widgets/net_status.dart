import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../firebase/refs.dart';
import '../l10n/l10n.dart';
import 'ui.dart';

/// Is the app actually talking to the server (not just its local cache)?
class Net {
  Net._();

  /// One quick read from the server. False = offline or very weak network.
  static Future<bool> online({Duration timeout = const Duration(seconds: 6)}) async {
    try {
      await Refs.platformConfig().get(const GetOptions(source: Source.server)).timeout(timeout);
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Waits until local changes reach the server.
  /// Returns false if they are still only on this device after [timeout].
  static Future<bool> synced({Duration timeout = const Duration(seconds: 8)}) async {
    try {
      await Refs.db.waitForPendingWrites().timeout(timeout);
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Before an important write (new person, payment...): warns when the
  /// network is weak. Returns false if the person chose to wait.
  static Future<bool> confirmIfOffline(BuildContext context) async {
    if (await online()) return true;
    if (!context.mounted) return false;
    return confirm(
      context,
      title: context.t('net_weak_title'),
      message: context.t('net_weak_msg'),
      okText: context.t('net_save_anyway'),
    );
  }

  /// After a write: tells the person whether it reached the server.
  static Future<void> reportSync(BuildContext context) async {
    final ok = await synced();
    if (!context.mounted) return;
    if (!ok) showSnack(context, context.t('net_pending'), error: true);
  }
}

/// Thin bar at the top when the app is working from its offline cache, or
/// still has changes waiting to be uploaded.
class OfflineBanner extends StatefulWidget {
  const OfflineBanner({super.key});

  @override
  State<OfflineBanner> createState() => _OfflineBannerState();
}

class _OfflineBannerState extends State<OfflineBanner> {
  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? _sub;
  StreamSubscription<void>? _sync;
  bool _fromCache = false;
  bool _pending = false;

  @override
  void initState() {
    super.initState();
    _sub = Refs.platformConfig().snapshots(includeMetadataChanges: true).listen(
      (s) {
        if (!mounted) return;
        setState(() => _fromCache = s.metadata.isFromCache);
      },
      onError: (_) {},
    );
    // pending writes on any document
    _sync = Refs.db.snapshotsInSync().listen((_) async {
      if (!mounted) return;
      final ok = await Net.synced(timeout: const Duration(milliseconds: 300));
      if (mounted) setState(() => _pending = !ok);
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    _sync?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_fromCache && !_pending) return const SizedBox.shrink();
    final cs = Theme.of(context).colorScheme;
    return Material(
      color: cs.tertiaryContainer,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        child: Row(
          children: [
            Icon(_fromCache ? Icons.cloud_off_rounded : Icons.cloud_upload_rounded, size: 18, color: cs.onTertiaryContainer),
            const Gap(8),
            Expanded(
              child: Text(
                context.t(_fromCache ? 'net_offline_bar' : 'net_pending_bar'),
                style: TextStyle(fontSize: 12.5, color: cs.onTertiaryContainer),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
