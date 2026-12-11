import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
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

    test('sends the API key and treats a wrong or missing key as not connected', () async {
      final api = ApiFaceRecognition()..baseUrl = 'https://face-api.contoh.id';
      String? sentKey;
      api.client = MockClient((req) async {
        sentKey = req.headers['X-API-Key'] ?? req.headers['x-api-key'];
        return http.Response(
          jsonEncode({
            'status': 'ok',
            'model': 'embedder_presentia.keras',
            'baseline_identities': 8,
            'key_required': true,
            'key_ok': sentKey == 'rahasia',
          }),
          200,
        );
      });

      final noKey = await api.checkHealth();
      expect(sentKey, isNull);
      expect(noKey.ok, isFalse);
      expect(noKey.error, 'Kunci API belum diisi.');

      api.apiKey = 'keliru';
      final wrong = await api.checkHealth();
      expect(sentKey, 'keliru');
      expect(wrong.ok, isFalse);
      expect(wrong.error, 'Kunci API salah.');

      api.apiKey = '  rahasia ';
      final right = await api.checkHealth();
      expect(sentKey, 'rahasia');
      expect(right.ok, isTrue);
      expect(right.baselineIdentities, 8);
    });

    test('shows the server message for refused requests', () {
      expect(
        ApiFaceRecognition.serverMessage(http.Response(jsonEncode({'ok': false, 'pesan': 'Terlalu banyak permintaan.'}), 429)),
        'Terlalu banyak permintaan.',
      );
      expect(ApiFaceRecognition.serverMessage(http.Response('', 401)), 'Kunci API salah atau belum diisi.');
      expect(ApiFaceRecognition.serverMessage(http.Response('<html>', 502)), 'Server merespons status HTTP 502.');
    });

    test('store keeps the API key and resets the connection status when it changes', () async {
      SharedPreferences.setMockInitialValues({});
      final store = SandboxStore();
      await store.load();
      store.setApiHealthForTest(const ApiHealthInfo(ok: true));
      await store.setApiKey(' rahasia ');
      expect(store.apiKey, 'rahasia');
      expect(store.apiHealth, isNull);
      expect(FaceRecognition.apiInstance.apiKey, 'rahasia');

      final reloaded = SandboxStore();
      await reloaded.load();
      expect(reloaded.apiKey, 'rahasia');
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
      expect(find.byKey(const ValueKey('input-api-key')), findsOneWidget);
      expect(tester.widget<TextField>(find.byKey(const ValueKey('input-api-key'))).obscureText, isTrue);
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
