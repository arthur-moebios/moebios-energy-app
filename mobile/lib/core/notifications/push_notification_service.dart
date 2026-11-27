import 'dart:async';
import 'dart:math';

import 'package:dio/dio.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../config/app_config.dart';
import '../network/api_client.dart';

enum PushSetupResult {
  enabled,
  permissionDenied,
  apnsUnavailable,
  firebaseUnavailable,
  serverUnavailable,
  reauthorizationRequired,
  failed,
}

enum PushTestResult {
  sent,
  noDevice,
  rateLimited,
  serviceUnavailable,
  reauthorizationRequired,
  failed,
}

/// What the person reads after tapping "Enviar alerta de teste".
String pushTestMessage(PushTestResult result) => switch (result) {
  PushTestResult.sent =>
    'Alerta de teste enviado. Ele deve aparecer em alguns segundos.',
  PushTestResult.rateLimited =>
    'Aguarde um minuto antes de enviar outro teste.',
  PushTestResult.noDevice =>
    'Nenhum aparelho recebeu o teste. Desative e ative os alertas de novo.',
  PushTestResult.serviceUnavailable =>
    'O serviço de notificações ainda não foi configurado.',
  PushTestResult.reauthorizationRequired =>
    'Entre novamente para liberar esta função.',
  PushTestResult.failed => 'Não foi possível enviar o teste. Tente de novo.',
};

class PushPreferenceStatus {
  const PushPreferenceStatus({
    required this.canEnable,
    required this.enabled,
    this.message,
  });

  final bool canEnable;
  final bool enabled;
  final String? message;
}

class PushNotificationService {
  PushNotificationService(
    this._apiClient, {
    FlutterSecureStorage? secureStorage,
    this.messaging,
  }) : _secureStorage = secureStorage ?? const FlutterSecureStorage();

  static const String _installationIdKey = 'mobile_push_installation_id';
  static const String _enabledKey = 'mobile_push_enabled';

  final ApiClient _apiClient;
  final FlutterSecureStorage _secureStorage;
  final FirebaseMessaging? messaging;
  StreamSubscription<String>? _tokenRefreshSubscription;

  FirebaseMessaging get _messagingInstance =>
      messaging ?? FirebaseMessaging.instance;

  Future<PushPreferenceStatus> status() async {
    if (!_firebaseAvailable) {
      return const PushPreferenceStatus(
        canEnable: false,
        enabled: false,
        message: 'As notificações ainda aguardam a configuração do Firebase.',
      );
    }

    if (defaultTargetPlatform == TargetPlatform.iOS &&
        !AppConfig.firebaseIosRemotePushEnabled) {
      return const PushPreferenceStatus(
        canEnable: false,
        enabled: false,
        message: 'O envio para iPhone depende da configuração do APNs.',
      );
    }

    try {
      final serverStatus = await _apiClient.notificationStatus();
      if (serverStatus['available'] != true) {
        return const PushPreferenceStatus(
          canEnable: false,
          enabled: false,
          message: 'O serviço de envio ainda não foi configurado no servidor.',
        );
      }

      final settings = await _messagingInstance.getNotificationSettings();
      final permissionGranted = _isPermissionGranted(
        settings.authorizationStatus,
      );
      final isEnabled =
          await _secureStorage.read(key: _enabledKey) == 'true' &&
          permissionGranted;

      return PushPreferenceStatus(
        canEnable: settings.authorizationStatus != AuthorizationStatus.denied,
        enabled: isEnabled,
        message: settings.authorizationStatus == AuthorizationStatus.denied
            ? 'A permissão está desativada nos ajustes do aparelho.'
            : null,
      );
    } on DioException catch (error) {
      if (error.response?.statusCode == 403) {
        return const PushPreferenceStatus(
          canEnable: false,
          enabled: false,
          message: 'Entre novamente para autorizar as notificações.',
        );
      }

      return const PushPreferenceStatus(
        canEnable: false,
        enabled: false,
        message: 'Não foi possível consultar o serviço de notificações.',
      );
    } catch (_) {
      return const PushPreferenceStatus(
        canEnable: false,
        enabled: false,
        message: 'Não foi possível consultar as notificações neste aparelho.',
      );
    }
  }

  Future<PushSetupResult> enable() async {
    if (!_firebaseAvailable) {
      return PushSetupResult.firebaseUnavailable;
    }

    if (defaultTargetPlatform == TargetPlatform.iOS &&
        !AppConfig.firebaseIosRemotePushEnabled) {
      return PushSetupResult.apnsUnavailable;
    }

    try {
      final serverStatus = await _apiClient.notificationStatus();
      if (serverStatus['available'] != true) {
        return PushSetupResult.serverUnavailable;
      }
    } on DioException catch (error) {
      return error.response?.statusCode == 403
          ? PushSetupResult.reauthorizationRequired
          : PushSetupResult.failed;
    } catch (_) {
      return PushSetupResult.failed;
    }

    try {
      final permission = await _messagingInstance.requestPermission(
        alert: true,
        badge: true,
        sound: true,
      );
      if (!_isPermissionGranted(permission.authorizationStatus)) {
        return PushSetupResult.permissionDenied;
      }

      if (defaultTargetPlatform == TargetPlatform.iOS &&
          !await _waitForApnsToken()) {
        return PushSetupResult.apnsUnavailable;
      }

      final token = await _registerForMessagingToken();
      if (token == null || token.isEmpty) {
        return PushSetupResult.failed;
      }

      final installationId = await _installationId();
      await _apiClient.registerPushDevice(
        installationId: installationId,
        platform: defaultTargetPlatform == TargetPlatform.iOS
            ? 'ios'
            : 'android',
        token: token,
      );
      await _secureStorage.write(key: _enabledKey, value: 'true');
      _listenForTokenRefresh();

      return PushSetupResult.enabled;
    } on DioException catch (error) {
      return error.response?.statusCode == 403
          ? PushSetupResult.reauthorizationRequired
          : PushSetupResult.failed;
    } catch (_) {
      return PushSetupResult.failed;
    }
  }

  /// Asks the server for a test alert on this installation. The server only
  /// ever sends to devices registered by the signed-in account.
  Future<PushTestResult> sendTest() async {
    try {
      final installationId = await _secureStorage.read(key: _installationIdKey);
      final result = await _apiClient.sendPushTest(
        installationId: installationId,
      );
      final sent = int.tryParse('${result['sent']}') ?? 0;
      return sent > 0 ? PushTestResult.sent : PushTestResult.noDevice;
    } on DioException catch (error) {
      return switch (error.response?.statusCode) {
        429 => PushTestResult.rateLimited,
        503 => PushTestResult.serviceUnavailable,
        403 || 401 => PushTestResult.reauthorizationRequired,
        _ => PushTestResult.failed,
      };
    } catch (_) {
      return PushTestResult.failed;
    }
  }

  Future<void> disable() async {
    await _tokenRefreshSubscription?.cancel();
    _tokenRefreshSubscription = null;
    final installationId = await _secureStorage.read(key: _installationIdKey);

    if (installationId != null) {
      try {
        await _apiClient.unregisterPushDevice(installationId);
      } catch (_) {
        // Token deletion below also prevents delivery to this installation.
      }
    }

    if (_firebaseAvailable) {
      try {
        await _messagingInstance.unregister();
      } catch (_) {
        // Keep logout available if the platform push service is unreachable.
      }
    }

    await _secureStorage.delete(key: _enabledKey);
  }

  Future<void> syncIfEnabled() async {
    if (!_firebaseAvailable ||
        await _secureStorage.read(key: _enabledKey) != 'true') {
      return;
    }
    if (defaultTargetPlatform == TargetPlatform.iOS &&
        !AppConfig.firebaseIosRemotePushEnabled) {
      return;
    }

    try {
      final settings = await _messagingInstance.getNotificationSettings();
      if (!_isPermissionGranted(settings.authorizationStatus)) {
        await _secureStorage.delete(key: _enabledKey);
        return;
      }
      if (defaultTargetPlatform == TargetPlatform.iOS &&
          !await _waitForApnsToken()) {
        return;
      }
      final token = await _registerForMessagingToken();
      if (token == null || token.isEmpty) {
        return;
      }
      final status = await _apiClient.notificationStatus();
      if (status['available'] != true) {
        return;
      }
      await _registerToken(token);
      _listenForTokenRefresh();
    } catch (_) {
      // A failed sync is retried on the next app launch or token refresh.
    }
  }

  Future<void> dispose() async {
    await _tokenRefreshSubscription?.cancel();
    _tokenRefreshSubscription = null;
  }

  bool get _firebaseAvailable => Firebase.apps.isNotEmpty;

  bool _isPermissionGranted(AuthorizationStatus status) =>
      status == AuthorizationStatus.authorized ||
      status == AuthorizationStatus.provisional;

  Future<bool> _waitForApnsToken() async {
    for (var attempt = 0; attempt < 12; attempt++) {
      if (await _messagingInstance.getAPNSToken() != null) {
        return true;
      }
      await Future<void>.delayed(const Duration(milliseconds: 500));
    }

    return false;
  }

  Future<String?> _registerForMessagingToken() async {
    final registration = Completer<String>();
    final registrationSubscription = _messagingInstance.onRegistered.listen((
      token,
    ) {
      if (!registration.isCompleted) {
        registration.complete(token);
      }
    });

    try {
      await _messagingInstance.register();
      return await registration.future.timeout(const Duration(seconds: 15));
    } on TimeoutException {
      return null;
    } finally {
      await registrationSubscription.cancel();
    }
  }

  Future<String> _installationId() async {
    final existingId = await _secureStorage.read(key: _installationIdKey);
    if (existingId != null && existingId.isNotEmpty) {
      return existingId;
    }

    final random = Random.secure();
    final bytes = List<int>.generate(16, (_) => random.nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    final hex = bytes
        .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
        .join();
    final id =
        '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
        '${hex.substring(12, 16)}-${hex.substring(16, 20)}-'
        '${hex.substring(20)}';

    await _secureStorage.write(key: _installationIdKey, value: id);

    return id;
  }

  void _listenForTokenRefresh() {
    if (_tokenRefreshSubscription != null) {
      return;
    }

    _tokenRefreshSubscription = _messagingInstance.onRegistered.listen((
      token,
    ) async {
      if (await _secureStorage.read(key: _enabledKey) != 'true') {
        return;
      }

      try {
        await _registerToken(token);
      } catch (_) {
        // The next app open will register the current token again.
      }
    });
  }

  Future<void> _registerToken(String token) async {
    await _apiClient.registerPushDevice(
      installationId: await _installationId(),
      platform: defaultTargetPlatform == TargetPlatform.iOS ? 'ios' : 'android',
      token: token,
    );
  }
}
