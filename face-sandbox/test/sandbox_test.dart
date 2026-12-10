import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:presentia_face_sandbox/app.dart';
import 'package:presentia_face_sandbox/core/theme.dart';
import 'package:presentia_face_sandbox/data/sandbox_store.dart';
import 'package:presentia_face_sandbox/services/face_recognition.dart';
import 'package:presentia_face_sandbox/widgets/common.dart';

void main() {
  group('EmbedderFaceRecognition math & template', () {
    test('normalize yields unit vector and cosine of identical vectors is 1.0', () {
      final v = EmbedderFaceRecognition.normalize([3.0, 4.0, 0.0]);
      expect(v[0], closeTo(0.6, 1e-9));
      expect(v[1], closeTo(0.8, 1e-9));
      expect(EmbedderFaceRecognition.cosine(v, v), closeTo(1.0, 1e-9));
    });

    test('encodeTemplate stores [mean, s1, s2, s3] and matchDetailed picks highest cosine', () {
      final s1 = [1.0, 0.0, 0.0, 0.0];
      final s2 = [0.8, 0.6, 0.0, 0.0];
      final s3 = [0.9, 0.0, 0.43588989, 0.0];
      final raw = EmbedderFaceRecognition.encodeTemplate([s1, s2, s3]);
      final decoded = EmbedderFaceRecognition.decodeTemplate(raw);
      expect(decoded.length, 4);

      final probe = [0.8, 0.6, 0.0, 0.0];
      final breakdown = EmbedderFaceRecognition.matchDetailed(probe, decoded);
      expect(breakdown.sampleScores.length, 3);
      expect(breakdown.sampleScores[1], closeTo(1.0, 1e-6));
      expect(breakdown.bestScore, closeTo(1.0, 1e-6));
      expect(breakdown.bestScore, greaterThanOrEqualTo(breakdown.meanScore));
    });
  });

  group('ApiFaceRecognition helpers', () {
    test('normalizes and validates server URLs', () {
      expect(ApiFaceRecognition.normalizeBaseUrl(' https://user-space.hf.space/// '), 'https://user-space.hf.space');
      expect(ApiFaceRecognition.isValidBaseUrl('https://user-space.hf.space'), isTrue);
      expect(ApiFaceRecognition.isValidBaseUrl('http://192.168.1.5:7860'), isTrue);
      expect(ApiFaceRecognition.isValidBaseUrl('not-a-url'), isFalse);
      expect(ApiFaceRecognition.isValidBaseUrl(''), isFalse);
    });
  });

  group('Liveness challenge', () {
    test('generateDailyLivenessChallenge produces 4 steps with all 3 actions and no adjacent duplicates', () {
      final rng = math.Random(123);
      for (var run = 0; run < 20; run++) {
        final steps = generateDailyLivenessChallenge(rng);
        expect(steps.length, 4);
        expect(steps.toSet(), {FaceStep.blink, FaceStep.turn, FaceStep.smile});
        for (var i = 1; i < steps.length; i++) {
          expect(steps[i], isNot(steps[i - 1]));
        }
      }
    });
  });

  group('MainShell bottom nav & visibility gating', () {
    testWidgets('switches between Lokal and Web API tabs and gates 3 verification buttons independently', (tester) async {
      tester.view.physicalSize = const Size(430, 1800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      SharedPreferences.setMockInitialValues({});
      final theme = ThemeController();
      final store = SandboxStore();
      await store.load();

      await tester.pumpWidget(FaceSandboxApp(theme: theme, store: store));
      await tester.pumpAndSettle();

      // Tab 0 (Lokal) before registration: verification buttons hidden
      expect(find.byKey(const ValueKey('nav-tab-local')), findsOneWidget);
      expect(find.byKey(const ValueKey('nav-tab-api')), findsOneWidget);
      expect(find.byKey(const ValueKey('btn-register-local')), findsOneWidget);
      expect(find.byKey(const ValueKey('btn-verify-standard-local')), findsNothing);
      expect(find.byKey(const ValueKey('btn-verify-shutter-local')), findsNothing);
      expect(find.byKey(const ValueKey('btn-verify-upload-local')), findsNothing);

      // Register local template -> local verification buttons appear
      final localTemplate = EmbedderFaceRecognition.encodeTemplate([
        List<double>.filled(128, 1.0),
        List<double>.filled(128, 1.0),
        List<double>.filled(128, 1.0),
      ]);
      await store.saveTemplate(localTemplate, backend: VerificationBackend.onDevice);
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('btn-verify-standard-local')), findsOneWidget);
      expect(find.byKey(const ValueKey('btn-verify-shutter-local')), findsOneWidget);
      expect(find.byKey(const ValueKey('btn-verify-upload-local')), findsOneWidget);

      // Switch to Tab 1 (Web API) -> server not ready yet: registration button disabled & verification hidden
      await tester.tap(find.byKey(const ValueKey('nav-tab-api')));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('input-api-url')), findsOneWidget);
      final regBtnBefore = tester.widget<PrimaryButton>(find.byKey(const ValueKey('btn-register-api')));
      expect(regBtnBefore.onPressed, isNull);
      expect(find.byKey(const ValueKey('btn-verify-standard-api')), findsNothing);
      expect(find.byKey(const ValueKey('btn-verify-shutter-api')), findsNothing);
      expect(find.byKey(const ValueKey('btn-verify-upload-api')), findsNothing);

      // Even if a face was previously saved, verification & re-register stay disabled while server is not ready
      await store.setApiUrl('https://user-presentia-face-api.hf.space');
      await store.saveTemplate(
        jsonEncode(List<double>.filled(128, 0.088)),
        backend: VerificationBackend.webApi,
      );
      await tester.pumpAndSettle();

      expect(tester.widget<SecondaryButton>(find.byKey(const ValueKey('btn-reregister-api'))).onPressed, isNull);
      final stdCardDisabled = tester.widget<AppCard>(
        find.descendant(of: find.byKey(const ValueKey('btn-verify-standard-api')), matching: find.byType(AppCard)),
      );
      expect(stdCardDisabled.onTap, isNull);

      // Mark server healthy -> re-register and all 3 Web API verification cards become active
      store.setApiHealthForTest(const ApiHealthInfo(ok: true, model: 'embedder_presentia.keras', baselineIdentities: 8, latencyMs: 120));
      await tester.pumpAndSettle();

      expect(tester.widget<SecondaryButton>(find.byKey(const ValueKey('btn-reregister-api'))).onPressed, isNotNull);
      final stdCardEnabled = tester.widget<AppCard>(
        find.descendant(of: find.byKey(const ValueKey('btn-verify-standard-api')), matching: find.byType(AppCard)),
      );
      expect(stdCardEnabled.onTap, isNotNull);
      expect(find.byKey(const ValueKey('btn-verify-shutter-api')), findsOneWidget);
      expect(find.byKey(const ValueKey('btn-verify-upload-api')), findsOneWidget);
      expect(find.byKey(const ValueKey('btn-clear-api')), findsOneWidget);

      // Clear Web API face -> Web API verification buttons disappear again
      await tester.tap(find.byKey(const ValueKey('btn-clear-api')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Hapus'));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('btn-verify-standard-api')), findsNothing);
      expect(find.byKey(const ValueKey('btn-verify-shutter-api')), findsNothing);
      expect(find.byKey(const ValueKey('btn-verify-upload-api')), findsNothing);
      expect(tester.widget<PrimaryButton>(find.byKey(const ValueKey('btn-register-api'))).onPressed, isNotNull);
    });
  });
}
