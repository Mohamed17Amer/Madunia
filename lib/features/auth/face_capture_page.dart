import 'package:camera/camera.dart';
import 'package:flutter/material.dart';

import '../../core/face/face_capture_service.dart';
import '../../core/face/face_service.dart';
import '../../core/l10n/l10n.dart';
import '../../core/widgets/ui.dart';

/// Live camera screen (same flow as CS Gawda): two random liveness
/// challenges, then a few frontal shots averaged into one embedding.
/// Pops with the embedding (`List<double>`) or null.
class FaceCapturePage extends StatefulWidget {
  final CameraDescription frontCamera;
  final int shots;
  const FaceCapturePage({super.key, required this.frontCamera, this.shots = 3});

  @override
  State<FaceCapturePage> createState() => _FaceCapturePageState();
}

class _FaceCapturePageState extends State<FaceCapturePage> {
  final _service = FaceCaptureService();
  bool _initializing = true;
  bool _timedOut = false;
  String? _error;
  late FaceProgress _progress = FaceProgress(FaceStep.lookStraight, 0, widget.shots, false);

  @override
  void initState() {
    super.initState();
    _start();
  }

  Future<void> _start() async {
    setState(() {
      _initializing = true;
      _timedOut = false;
      _error = null;
    });
    try {
      await _service.initialize(widget.frontCamera);
      if (!mounted) return;
      setState(() => _initializing = false);
      await _service.run(
        shots: widget.shots,
        onProgress: (p) {
          if (mounted) setState(() => _progress = p);
        },
        onDone: (e) {
          if (mounted) Navigator.pop(context, e);
        },
        onTimeout: () {
          if (mounted) setState(() => _timedOut = true);
        },
      );
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    }
  }

  String _hint(BuildContext context) {
    if (!_progress.faceOk) return context.t('face_step_show');
    return switch (_progress.step) {
      FaceStep.turnHead => context.t('face_step_turn'),
      FaceStep.blink => context.t('face_step_blink'),
      FaceStep.smile => context.t('face_step_smile'),
      FaceStep.holdStill => '${context.t('face_step_hold')} (${_progress.shotsDone}/${_progress.shotsTotal})',
      _ => context.t('face_step_look'),
    };
  }

  @override
  void dispose() {
    _service.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Colors.black,
    appBar: AppBar(backgroundColor: Colors.black, foregroundColor: Colors.white, title: Text(context.t('face_cam_title'))),
    body: Center(
      child: _initializing
          ? const CircularProgressIndicator(color: Colors.white)
          : _error != null
              ? Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(_error!, style: const TextStyle(color: Colors.white), textAlign: TextAlign.center),
                      const Gap(16),
                      FilledButton(onPressed: _start, child: Text(context.t('retry'))),
                    ],
                  ),
                )
              : Stack(
                  alignment: Alignment.center,
                  children: [
                    if (_service.controller != null) CameraPreview(_service.controller!),
                    Positioned(
                      bottom: 32,
                      left: 24,
                      right: 24,
                      child: Column(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                            decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(14)),
                            child: Text(_hint(context), textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 16)),
                          ),
                          if (_timedOut) ...[
                            const Gap(12),
                            Text(context.t('face_timeout'), style: const TextStyle(color: Colors.orangeAccent)),
                            const Gap(8),
                            FilledButton(onPressed: _start, child: Text(context.t('retry'))),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
    ),
  );
}

/// Opens the camera and returns a face embedding, or null.
Future<List<double>?> captureFace(BuildContext context, {int shots = 3}) async {
  if (!const FaceService().supported) return null;
  final cam = await FaceCaptureService.findFrontCamera();
  if (cam == null) {
    if (context.mounted) showSnack(context, context.t('face_no_camera'), error: true);
    return null;
  }
  if (!context.mounted) return null;
  return Navigator.of(context).push<List<double>>(
    MaterialPageRoute(fullscreenDialog: true, builder: (_) => FaceCapturePage(frontCamera: cam, shots: shots)),
  );
}

/// Face check for [uid]. True = same person as enrolled on this phone.
Future<bool> verifyFace(BuildContext context, String uid) async {
  final e = await captureFace(context);
  if (e == null) return false;
  final ok = await const FaceService().matches(uid, e);
  if (!ok && context.mounted) showSnack(context, context.t('face_no_match'), error: true);
  return ok;
}
