import 'package:flutter/material.dart';
import 'package:madunia_face/madunia_face.dart';

import '../../core/face/face_service.dart';
import '../../core/l10n/l10n.dart';
import '../../core/widgets/ui.dart';

FaceTexts _texts(BuildContext context) => FaceTexts(
  title: context.t('face_cam_title'),
  showFace: context.t('face_step_show'),
  turnHead: context.t('face_step_turn'),
  blink: context.t('face_step_blink'),
  smile: context.t('face_step_smile'),
  holdStill: context.t('face_step_hold'),
  lookStraight: context.t('face_step_look'),
  timeout: context.t('face_timeout'),
  retry: context.t('retry'),
);

/// Opens the camera and returns a face print, or null.
Future<List<double>?> captureFace(BuildContext context, {int shots = 3}) async {
  final (emb, err) = await FaceEngine.capture(context, texts: _texts(context), shots: shots);
  if (err == FaceCaptureError.noCamera && context.mounted) {
    showSnack(context, context.t('face_no_camera'), error: true);
  }
  return emb;
}

/// Face check for [uid]. True = same person as enrolled on this phone.
Future<bool> verifyFace(BuildContext context, String uid) async {
  final e = await captureFace(context);
  if (e == null) return false;
  final ok = await const FaceService().matches(uid, e);
  if (!ok && context.mounted) showSnack(context, context.t('face_no_match'), error: true);
  return ok;
}
