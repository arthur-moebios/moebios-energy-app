abstract final class AppConfig {
  static const String apiBaseUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: 'https://app.moebiosenergy.com.br/api/v1',
  );
  static const String siteBaseUrl = String.fromEnvironment(
    'SITE_BASE_URL',
    defaultValue: 'https://app.moebiosenergy.com.br',
  );
  static const String oauthClientId = String.fromEnvironment(
    'MOBILE_OAUTH_CLIENT_ID',
    defaultValue: '01a14759-8b1e-705d-b96d-f987bb14d51b',
  );
  static const String oauthRedirectUri =
      'com.moebiosenergy.mobile://oauth2redirect';
  static const List<String> oauthScopes = [
    'user:read',
    'plants:read',
    'plants:write',
    'telemetry:read',
    'reports:read',
    'diagram:read',
    'diagram:write',
    'settings:write',
    'events:read',
    'notifications:manage',
  ];

  static const bool firebaseIosRemotePushEnabled = bool.fromEnvironment(
    'FIREBASE_IOS_REMOTE_PUSH_ENABLED',
    defaultValue: false,
  );

  static Uri get authorizationEndpoint =>
      Uri.parse('$siteBaseUrl/oauth/authorize');

  static Uri get tokenEndpoint => Uri.parse('$siteBaseUrl/oauth/token');
}
