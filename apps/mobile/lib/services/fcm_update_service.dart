import 'dart:async';
import 'dart:developer' as developer;
import 'package:core/core.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

/// Handler top-level de mensajes FCM cuando MyLifeOS está en segundo plano o cerrada.
@pragma('vm:entry-point')
Future<void> myLifeOSFcmBackgroundHandler(RemoteMessage message) async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    await Firebase.initializeApp();
  } catch (_) {}
  await FcmUpdateService.handleRemoteUpdateMessage(message);
}

/// Servicio resiliente de push instantáneo (FCM) para avisos de nueva versión
/// de MyLifeOS y WalletAI. Si aún no existe `google-services.json`, se desactiva
/// en silencio sin afectar el arranque ni el respaldo de WorkManager cada 2h.
class FcmUpdateService {
  static const String myLifeOSTopic = 'releases_mylifeos';
  static const String walletAiTopic = 'releases_walletai';

  static bool _initialized = false;

  static Future<void> initialize({
    required void Function(String route) onNavigate,
  }) async {
    if (_initialized) return;
    try {
      await Firebase.initializeApp();
      _initialized = true;
    } catch (e) {
      developer.log(
        'FCM no activo todavía (falta google-services.json): $e',
        name: 'MyLifeOS.FCM',
      );
      return;
    }

    try {
      FirebaseMessaging.onBackgroundMessage(myLifeOSFcmBackgroundHandler);
      final messaging = FirebaseMessaging.instance;
      await messaging.requestPermission(
        alert: true,
        badge: true,
        sound: true,
      );

      // Suscripción automática a tópicos de releases del ecosistema
      unawaited(messaging.subscribeToTopic(myLifeOSTopic));
      unawaited(messaging.subscribeToTopic(walletAiTopic));

      // Mensajes push mientras la app está abierta
      FirebaseMessaging.onMessage.listen((RemoteMessage message) {
        unawaited(handleRemoteUpdateMessage(message));
      });

      // Al tocar una notificación FCM con la app en background
      FirebaseMessaging.onMessageOpenedApp.listen((RemoteMessage message) {
        _routeFromMessage(message, onNavigate);
      });

      // Al abrir la app en frío desde una notificación FCM
      final initialMsg = await messaging.getInitialMessage();
      if (initialMsg != null) {
        _routeFromMessage(initialMsg, onNavigate);
      }

      developer.log(
        'FCM inicializado y suscrito a $myLifeOSTopic / $walletAiTopic',
        name: 'MyLifeOS.FCM',
      );
    } catch (e) {
      developer.log('Error configurando FCM: $e', name: 'MyLifeOS.FCM');
    }
  }

  static void _routeFromMessage(
    RemoteMessage message,
    void Function(String route) onNavigate,
  ) {
    final app = (message.data['app'] ?? '').toString().toLowerCase();
    if (app == 'walletai') {
      onNavigate('/finanzas');
    } else {
      onNavigate('/home');
    }
  }

  static Future<void> handleRemoteUpdateMessage(RemoteMessage message) async {
    final data = message.data;
    if (data['type']?.toString() != 'app_update') return;

    final app = (data['app'] ?? 'mylifeos').toString().toLowerCase();
    final version = (data['version'] ?? '').toString().trim();
    final body = data['body']?.toString();
    if (version.isEmpty) return;

    final plugin = FlutterLocalNotificationsPlugin();
    await plugin.initialize(
      const InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
      ),
    );

    if (app == 'walletai') {
      await WalletUpdateNotifier(plugin).notifyIfNewerVersion(version);
    } else {
      await MyLifeOSUpdateNotifier(plugin)
          .notifyIfNewerVersion(version, customBody: body);
    }
  }
}
