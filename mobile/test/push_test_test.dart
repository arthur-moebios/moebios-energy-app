import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moebios_mobile/core/app_state.dart';
import 'package:moebios_mobile/core/auth/auth_repository.dart';
import 'package:moebios_mobile/core/network/api_client.dart';
import 'package:moebios_mobile/core/notifications/push_notification_service.dart';
import 'package:moebios_mobile/core/providers.dart';
import 'package:moebios_mobile/features/settings/settings_screen.dart';

import 'support.dart';

class _FakeApi extends ApiClient {
  _FakeApi({this.response, this.status}) : super(AuthRepository());

  final JsonMap? response;
  final int? status;
  final calls = <String?>[];

  @override
  Future<JsonMap> sendPushTest({String? installationId}) async {
    calls.add(installationId);
    if (status != null) {
      throw DioException(
        requestOptions: RequestOptions(path: '/notifications/test'),
        response: Response(
          requestOptions: RequestOptions(path: '/notifications/test'),
          statusCode: status,
        ),
      );
    }
    return response ?? {'sent': 0, 'failed': 0, 'expired': 0};
  }
}

class _FakeService extends PushNotificationService {
  _FakeService(this.result) : super(_FakeApi());

  final PushTestResult result;
  int tests = 0;

  @override
  Future<PushTestResult> sendTest() async {
    tests++;
    return result;
  }
}

void main() {
  group('PushNotificationService.sendTest', () {
    setUp(
      () => FlutterSecureStorage.setMockInitialValues({
        'mobile_push_installation_id': '2f0d6f0e-1f4e-4f67-9d3c-7d0f4c8f1a11',
      }),
    );

    test('reports a delivered test', () async {
      final api = _FakeApi(response: {'sent': 1, 'failed': 0, 'expired': 0});
      expect(
        await PushNotificationService(api).sendTest(),
        PushTestResult.sent,
      );
      // Only this installation is asked to receive the test.
      expect(api.calls, ['2f0d6f0e-1f4e-4f67-9d3c-7d0f4c8f1a11']);
    });

    test('says when no device received it', () async {
      final api = _FakeApi(response: {'sent': 0, 'failed': 1, 'expired': 0});
      expect(
        await PushNotificationService(api).sendTest(),
        PushTestResult.noDevice,
      );
    });

    test('maps the server errors to plain results', () async {
      Future<PushTestResult> run(int status) =>
          PushNotificationService(_FakeApi(status: status)).sendTest();

      expect(await run(429), PushTestResult.rateLimited);
      expect(await run(503), PushTestResult.serviceUnavailable);
      expect(await run(403), PushTestResult.reauthorizationRequired);
      expect(await run(500), PushTestResult.failed);
    });
  });

  test('every result has a message for the person', () {
    expect(
      pushTestMessage(PushTestResult.sent),
      'Alerta de teste enviado. Ele deve aparecer em alguns segundos.',
    );
    expect(
      pushTestMessage(PushTestResult.rateLimited),
      'Aguarde um minuto antes de enviar outro teste.',
    );
    for (final result in PushTestResult.values) {
      expect(pushTestMessage(result), isNotEmpty);
    }
  });

  group('settings screen', () {
    Future<_FakeService> pump(
      WidgetTester tester, {
      required bool enabled,
      PushTestResult result = PushTestResult.sent,
    }) async {
      useNarrowPhone(tester, height: 4000);
      addTearDown(tester.view.reset);
      final service = _FakeService(result);
      await tester.pumpWidget(
        app(
          const SettingsScreen(),
          overrides: [
            bootstrapProvider.overrideWith(
              (ref) async => AppBootstrap.fromResponses(
                {
                  'user': {'id': 1, 'name': 'Pessoa de teste'},
                  'requires_plant_selection': false,
                },
                {
                  'plants': [
                    {'id': 1, 'name': 'Planta de teste'},
                  ],
                },
              ),
            ),
            selectedPlantProvider.overrideWith(() => FixedPlant(1)),
            pushNotificationServiceProvider.overrideWithValue(service),
            pushPreferenceStatusProvider.overrideWith(
              (ref) async =>
                  PushPreferenceStatus(canEnable: true, enabled: enabled),
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();
      return service;
    }

    testWidgets('offers the test next to "Alertas neste aparelho"', (
      tester,
    ) async {
      final service = await pump(tester, enabled: true);

      expect(find.text('Alertas neste aparelho'), findsOneWidget);
      final button = find.byKey(const ValueKey('push-test-button'));
      await tester.ensureVisible(button);
      expect(find.text('Enviar alerta de teste'), findsOneWidget);

      await tester.tap(button);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(service.tests, 1);
      expect(
        find.text(
          'Alerta de teste enviado. Ele deve aparecer em alguns segundos.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('shows the rate-limit message', (tester) async {
      await pump(tester, enabled: true, result: PushTestResult.rateLimited);
      final button = find.byKey(const ValueKey('push-test-button'));
      await tester.ensureVisible(button);
      await tester.tap(button);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(
        find.text('Aguarde um minuto antes de enviar outro teste.'),
        findsOneWidget,
      );
    });

    testWidgets('hides the test while alerts are off', (tester) async {
      final service = await pump(tester, enabled: false);

      expect(find.text('Alertas neste aparelho'), findsOneWidget);
      expect(find.byKey(const ValueKey('push-test-button')), findsNothing);
      expect(service.tests, 0);
    });
  });
}
