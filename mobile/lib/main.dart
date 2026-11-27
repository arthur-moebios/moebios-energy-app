import 'dart:async';

import 'package:flutter/material.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'core/providers.dart';
import 'core/config/firebase_app_config.dart';
import 'core/theme/app_theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final firebaseOptions = FirebaseAppConfig.currentPlatform;
  if (firebaseOptions != null) {
    try {
      await Firebase.initializeApp(options: firebaseOptions);
      FirebaseMessaging.onBackgroundMessage(moebiosFirebaseBackgroundHandler);
    } catch (_) {
      // Keep monitoring available if a platform's Firebase setup is incomplete.
    }
  }
  await initializeDateFormatting('pt_BR');
  runApp(const ProviderScope(child: MoebiosApp()));
}

@pragma('vm:entry-point')
Future<void> moebiosFirebaseBackgroundHandler(RemoteMessage message) async {
  final firebaseOptions = FirebaseAppConfig.currentPlatform;
  if (Firebase.apps.isEmpty && firebaseOptions != null) {
    await Firebase.initializeApp(options: firebaseOptions);
  }
}

class MoebiosApp extends ConsumerStatefulWidget {
  const MoebiosApp({super.key});

  @override
  ConsumerState<MoebiosApp> createState() => _MoebiosAppState();
}

class _MoebiosAppState extends ConsumerState<MoebiosApp> {
  final GlobalKey<ScaffoldMessengerState> _messengerKey =
      GlobalKey<ScaffoldMessengerState>();
  StreamSubscription<RemoteMessage>? _foregroundSubscription;
  StreamSubscription<RemoteMessage>? _openedSubscription;

  @override
  void initState() {
    super.initState();
    if (Firebase.apps.isEmpty) {
      return;
    }
    _foregroundSubscription = FirebaseMessaging.onMessage.listen(
      _showForegroundAlert,
    );
    _openedSubscription = FirebaseMessaging.onMessageOpenedApp.listen(
      _openAlerts,
    );
    unawaited(_routeInitialAlert());
  }

  @override
  void dispose() {
    unawaited(_foregroundSubscription?.cancel());
    unawaited(_openedSubscription?.cancel());
    super.dispose();
  }

  Future<void> _routeInitialAlert() async {
    final message = await FirebaseMessaging.instance.getInitialMessage();
    if (message != null && mounted) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          _openAlerts(message);
        }
      });
    }
  }

  void _showForegroundAlert(RemoteMessage message) {
    final notification = message.notification;
    _messengerKey.currentState?.showSnackBar(
      SnackBar(
        content: Text(
          notification?.body ?? 'Há uma nova atualização da sua instalação.',
        ),
        action: SnackBarAction(
          label: 'Ver alertas',
          onPressed: () => _openAlerts(message),
        ),
      ),
    );
  }

  void _openAlerts(RemoteMessage message) {
    final plantId = int.tryParse(message.data['plant_id']?.toString() ?? '');
    if (plantId != null && plantId > 0) {
      ref.read(selectedPlantProvider.notifier).select(plantId);
    }
    ref.read(routerProvider).go('/alerts');
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(pushNotificationServiceProvider);

    return MaterialApp.router(
      title: 'Moebios Energy',
      debugShowCheckedModeBanner: false,
      scaffoldMessengerKey: _messengerKey,
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      themeMode: ref.watch(themeModeProvider),
      locale: const Locale('pt', 'BR'),
      supportedLocales: const [Locale('pt', 'BR')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      routerConfig: ref.watch(routerProvider),
    );
  }
}
