import 'package:camera/camera.dart';
import 'package:flutter/material.dart';

import 'face_api.dart';
import 'face_capture_service.dart';

/// Live camera screen (same flow as CS Gawda): two random liveness
/// challenges, then a few frontal shots averaged into one embedding.
/// Pops with the embedding (`List<double>`) or null.
class FaceCapturePage extends StatefulWidget {
  final CameraDescription frontCamera;
  final int shots;
  final FaceTexts texts;
  const FaceCapturePage({super.key, required this.frontCamera, required this.texts, this.shots = 3});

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

  String _hint() {
    final t = widget.texts;
    if (!_progress.faceOk) return t.showFace;
    return switch (_progress.step) {
      FaceStep.turnHead => t.turnHead,
      FaceStep.blink => t.blink,
      FaceStep.smile => t.smile,
      FaceStep.holdStill => '${t.holdStill} (${_progress.shotsDone}/${_progress.shotsTotal})',
      _ => t.lookStraight,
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
    appBar: AppBar(backgroundColor: Colors.black, foregroundColor: Colors.white, title: Text(widget.texts.title)),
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
                      const SizedBox(height: 16),
                      FilledButton(onPressed: _start, child: Text(widget.texts.retry)),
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
                            child: Text(_hint(), textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 16)),
                          ),
                          if (_timedOut) ...[
                            const SizedBox(height: 12),
                            Text(widget.texts.timeout, style: const TextStyle(color: Colors.orangeAccent)),
                            const SizedBox(height: 8),
                            FilledButton(onPressed: _start, child: Text(widget.texts.retry)),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
    ),
  );
}
