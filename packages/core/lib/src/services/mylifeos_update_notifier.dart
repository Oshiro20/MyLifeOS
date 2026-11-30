import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:http/http.dart' as http;
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

/// Consulta GitHub releases de MyLifeOS y notifica si hay una versión nueva
/// cuyo APK ya fue subido y está listo para descargar.
class MyLifeOSUpdateNotifier {
  static const _repoOwner = 'Oshiro20';
  static const _repoName = 'MyLifeOS';
  static const _prefKey = 'mylifeos_notif_last_notified_version';
  static const _notifId = 9002;

  final FlutterLocalNotificationsPlugin _notifications;

  MyLifeOSUpdateNotifier(this._notifications);

  /// Devuelve la nueva versión si hay una disponible para instalar,
  /// o null si ya estamos en la más reciente o aún no existe el APK.
  /// Si [rethrowOnNetworkError] es true, relanza errores de red para que
  /// WorkManager reprograme el reintento con backoff exponencial.
  Future<String?> checkForUpdates({bool rethrowOnNetworkError = false}) async {
    try {
      final packageInfo = await PackageInfo.fromPlatform();
      final currentVersion = packageInfo.version;

      final latestTag = await _fetchLatestReadyTag();
      if (latestTag == null) return null;

      final latestVersion = latestTag.replaceFirst(RegExp(r'^v', caseSensitive: false), '');
      if (!isVersionGreater(latestVersion, currentVersion)) {
        return null;
      }

      await notifyIfNewerVersion(latestTag);
      return latestTag;
    } catch (e) {
      debugPrint('[MyLifeOSUpdateNotifier] Error: $e');
      if (rethrowOnNetworkError) rethrow;
      return null;
    }
  }

  /// Muestra la notificación (deduplicada por versión) cuando llega un aviso
  /// tanto desde WorkManager como instantáneamente vía FCM.
  Future<bool> notifyIfNewerVersion(String latestTag, {String? customBody}) async {
    try {
      final packageInfo = await PackageInfo.fromPlatform();
      final latestVersion =
          latestTag.replaceFirst(RegExp(r'^v', caseSensitive: false), '');
      if (!isVersionGreater(latestVersion, packageInfo.version)) {
        return false;
      }

      final prefs = await SharedPreferences.getInstance();
      final lastNotified = prefs.getString(_prefKey);
      if (lastNotified == latestTag) return false;

      await prefs.setString(_prefKey, latestTag);
      await _showNotification(latestTag, customBody: customBody);
      return true;
    } catch (e) {
      debugPrint('[MyLifeOSUpdateNotifier] notifyIfNewerVersion error: $e');
      return false;
    }
  }

  /// Compara dos versiones semánticas ignorando sufijos +build / -pre.
  /// Retorna true si latest > current.
  static bool isVersionGreater(String latest, String current) {
    List<int> parse(String raw) {
      final clean =
          raw.trim().replaceFirst(RegExp(r'^v', caseSensitive: false), '');
      final base = clean.split('+').first.split('-').first;
      return base.split('.').map((s) => int.tryParse(s) ?? 0).toList();
    }

    final latestParts = parse(latest);
    final currentParts = parse(current);
    final maxLen = math.max(latestParts.length, currentParts.length);

    for (var i = 0; i < maxLen; i++) {
      final l = i < latestParts.length ? latestParts[i] : 0;
      final c = i < currentParts.length ? currentParts[i] : 0;
      if (l > c) return true;
      if (l < c) return false;
    }
    return false;
  }

  /// Lanza el enlace en el navegador hacia la página de Releases.
  static Future<void> launchUpdater() async {
    final uri =
        Uri.parse('https://github.com/$_repoOwner/$_repoName/releases/latest');
    if (!await launchUrl(uri, mode: LaunchMode.externalApplication)) {
      debugPrint('No se pudo abrir $uri');
    }
  }

  Future<String?> _fetchLatestReadyTag() async {
    final uri = Uri.parse(
      'https://api.github.com/repos/$_repoOwner/$_repoName/releases/latest',
    );
    final response = await http
        .get(uri, headers: {'Accept': 'application/vnd.github+json'})
        .timeout(const Duration(seconds: 12));
    if (response.statusCode != 200) return null;
    final json = jsonDecode(response.body) as Map<String, dynamic>;
    final tag = json['tag_name']?.toString();
    if (tag == null || tag.isEmpty) return null;

    // Verificar que exista al menos un APK subido y listo antes de notificar
    final assets = (json['assets'] as List<dynamic>? ?? [])
        .whereType<Map<String, dynamic>>();
    final hasReadyApk = assets.any((a) {
      final name = (a['name']?.toString() ?? '').toLowerCase();
      final state = (a['state']?.toString() ?? 'uploaded').toLowerCase();
      final url = a['browser_download_url']?.toString() ?? '';
      return name.endsWith('.apk') && state == 'uploaded' && url.isNotEmpty;
    });
    if (!hasReadyApk) return null;
    return tag;
  }

  Future<void> _showNotification(String version, {String? customBody}) async {
    const androidDetails = AndroidNotificationDetails(
      'mylifeos_updates_v2',
      'Actualizaciones de MyLifeOS',
      channelDescription: 'Avisos inmediatos cuando hay una nueva versión lista',
      importance: Importance.max,
      priority: Priority.max,
      icon: '@mipmap/ic_launcher',
      actions: [
        AndroidNotificationAction(
          'open_update_mylifeos',
          '⬇️ Actualizar ahora',
          showsUserInterface: true,
        ),
      ],
    );
    const details = NotificationDetails(android: androidDetails);
    await _notifications.show(
      _notifId,
      '✨ Nueva versión de MyLifeOS ($version)',
      customBody ??
          'MyLifeOS $version ya está lista para descargar e instalar.',
      details,
      payload: 'update_mylifeos',
    );
  }
}
