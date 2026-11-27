import 'package:flutter_appauth/flutter_appauth.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../config/app_config.dart';

class AuthSession {
  const AuthSession({required this.accessToken});

  final String accessToken;
}

class AuthRepository {
  AuthRepository({FlutterAppAuth? appAuth, FlutterSecureStorage? secureStorage})
    : _appAuth = appAuth ?? const FlutterAppAuth(),
      _secureStorage = secureStorage ?? const FlutterSecureStorage();

  static const _accessTokenKey = 'oauth_access_token';
  static const _refreshTokenKey = 'oauth_refresh_token';
  static const _expiresAtKey = 'oauth_access_expires_at';

  final FlutterAppAuth _appAuth;
  final FlutterSecureStorage _secureStorage;

  AuthorizationServiceConfiguration get _serviceConfiguration =>
      AuthorizationServiceConfiguration(
        authorizationEndpoint: AppConfig.authorizationEndpoint.toString(),
        tokenEndpoint: AppConfig.tokenEndpoint.toString(),
      );

  Future<AuthSession> signIn() async {
    if (AppConfig.oauthClientId.isEmpty) {
      throw StateError(
        'O aplicativo ainda não foi configurado para autenticação.',
      );
    }

    final response = await _appAuth.authorizeAndExchangeCode(
      AuthorizationTokenRequest(
        AppConfig.oauthClientId,
        AppConfig.oauthRedirectUri,
        serviceConfiguration: _serviceConfiguration,
        scopes: AppConfig.oauthScopes,
      ),
    );
    final accessToken = response.accessToken;
    if (accessToken == null || accessToken.isEmpty) {
      throw StateError('O servidor não retornou uma sessão válida.');
    }

    await _saveTokens(
      accessToken: accessToken,
      refreshToken: response.refreshToken,
      expiresAt: response.accessTokenExpirationDateTime,
    );

    return AuthSession(accessToken: accessToken);
  }

  Future<AuthSession?> restore() async {
    try {
      final token = await validAccessToken();
      return token == null ? null : AuthSession(accessToken: token);
    } catch (_) {
      await clearSession();
      return null;
    }
  }

  Future<String?> validAccessToken() async {
    final accessToken = await _secureStorage.read(key: _accessTokenKey);
    if (accessToken == null || accessToken.isEmpty) {
      return null;
    }

    final expiresAtValue = await _secureStorage.read(key: _expiresAtKey);
    final expiresAt = expiresAtValue == null
        ? null
        : DateTime.tryParse(expiresAtValue);
    if (expiresAt == null ||
        expiresAt.isAfter(DateTime.now().add(const Duration(minutes: 2)))) {
      return accessToken;
    }

    final refreshToken = await _secureStorage.read(key: _refreshTokenKey);
    if (refreshToken == null || refreshToken.isEmpty) {
      await clearSession();
      return null;
    }

    final response = await _appAuth.token(
      TokenRequest(
        AppConfig.oauthClientId,
        AppConfig.oauthRedirectUri,
        serviceConfiguration: _serviceConfiguration,
        refreshToken: refreshToken,
        scopes: AppConfig.oauthScopes,
      ),
    );
    final refreshedToken = response.accessToken;
    if (refreshedToken == null || refreshedToken.isEmpty) {
      await clearSession();
      return null;
    }

    await _saveTokens(
      accessToken: refreshedToken,
      refreshToken: response.refreshToken ?? refreshToken,
      expiresAt: response.accessTokenExpirationDateTime,
    );

    return refreshedToken;
  }

  Future<void> signOut() async {
    await clearSession();
  }

  Future<void> clearSession() async {
    await _secureStorage.delete(key: _accessTokenKey);
    await _secureStorage.delete(key: _refreshTokenKey);
    await _secureStorage.delete(key: _expiresAtKey);
  }

  Future<void> _saveTokens({
    required String accessToken,
    required String? refreshToken,
    required DateTime? expiresAt,
  }) async {
    await _secureStorage.write(key: _accessTokenKey, value: accessToken);
    if (refreshToken != null) {
      await _secureStorage.write(key: _refreshTokenKey, value: refreshToken);
    } else {
      await _secureStorage.delete(key: _refreshTokenKey);
    }

    final effectiveExpiry =
        expiresAt ?? DateTime.now().add(const Duration(hours: 1));
    await _secureStorage.write(
      key: _expiresAtKey,
      value: effectiveExpiry.toIso8601String(),
    );
  }
}
