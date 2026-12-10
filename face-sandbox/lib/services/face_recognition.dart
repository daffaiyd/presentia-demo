import 'package:camera/camera.dart';
import 'package:flutter/material.dart';

import 'api_face_recognition.dart';
import 'embedder_face_recognition.dart';

export 'api_face_recognition.dart' show ApiFaceRecognition, ApiHealthInfo, ApiVerifyResult;
export 'embedder_face_recognition.dart' show EmbedderFaceRecognition, MatchBreakdown;
export 'face_liveness.dart'
    show
        LivenessFaceRecognition,
        LivenessOutcome,
        LivenessTracker,
        framingHint,
        framingHintForBox,
        generateDailyLivenessChallenge,
        kDailyLivenessSteps,
        kLivenessFlagThreshold,
        kLivenessStepTimeout;

/// Langkah liveness yang diminta dari pengguna.
enum FaceStep { straight, blink, turn, smile }

extension FaceStepX on FaceStep {
  String get instruction => switch (this) {
        FaceStep.straight => 'Lihat lurus ke kamera',
        FaceStep.blink => 'Kedipkan mata perlahan',
        FaceStep.turn => 'Tolehkan kepala perlahan',
        FaceStep.smile => 'Tersenyum sebentar',
      };

  IconData get icon => switch (this) {
        FaceStep.straight => Icons.center_focus_weak_rounded,
        FaceStep.blink => Icons.visibility_outlined,
        FaceStep.turn => Icons.swap_horiz_rounded,
        FaceStep.smile => Icons.sentiment_satisfied_alt_rounded,
      };
}

/// Satu sampel wajah dari [FaceRecognition.capture].
class FaceSample {
  final Object? data;
  final String? error;

  const FaceSample.ok(Object this.data) : error = null;
  const FaceSample.fail(String this.error) : data = null;

  bool get ok => data != null;
}

/// Hasil menunggu satu langkah liveness.
enum StepResult { done, wrongAction, faceChanged, timeout, cancelled }

/// Kontrak pengenalan wajah Presentia (identik dengan cabang `collab-face-recognition`).
abstract class FaceRecognition {
  /// Implementasi on-device: model MobileNetV2 128-D (`embedder_presentia.tflite`).
  static FaceRecognition instance = EmbedderFaceRecognition();

  /// Implementasi Web API: server FastAPI (`embedder_presentia.keras` + Haar Cascade + margin 0,04).
  static ApiFaceRecognition apiInstance = ApiFaceRecognition();

  CameraController? get controller;

  Future<String?> open();

  void resetFaceSession() {}

  Future<StepResult> waitForStep(
    FaceStep step, {
    required void Function(String? hint) onHint,
    required void Function(bool seen) onFace,
    bool detectWrongAction = false,
    bool trackFace = false,
    Duration? timeout,
  });

  Future<FaceSample> capture();

  bool sameFace(FaceSample a, FaceSample b);

  String buildTemplate(List<FaceSample> samples);

  double score(FaceSample sample, String template);

  double get threshold;

  void cancel();

  Future<void> close();
}
