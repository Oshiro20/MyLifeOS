import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

/// Consulta GitHub releases de WalletAI desde MyLifeOS y notifica en alta
/// prioridad si hay una versión nueva con APK listo para descargar.
class WalletUpdateNotifier {
  static const _repoOwner = 'Oshiro20';
  static const _repoName = 'WalletAI';
  static const _prefKey = 'wallet_ai_last_known_version';
  static const _notifId = 9001;

  final FlutterLocalNotificationsPlugin _notifications;

  WalletUpdateNotifier(this._notifications);

  Future<void> checkForUpdates({bool rethrowOnNetworkError = false}) async {
    try {
      final latestVersion = await _fetchLatestReadyVersion();
      if (latestVersion == null) return;
      await notifyIfNewerVersion(latestVersion);
    } catch (e) {
      debugPrint('[WalletUpdateNotifier] Error: $e');
      if (rethrowOnNetworkError) rethrow;
    }
  }

  Future<bool> notifyIfNewerVersion(String latestVersion) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final lastKnown = prefs.getString(_prefKey);
      if (lastKnown == latestVersion) return false;

      await prefs.setString(_prefKey, latestVersion);
      if (lastKnown != null) {
        await _showNotification(latestVersion);
        return true;
      }
      return false;
    } catch (e) {
      debugPrint('[WalletUpdateNotifier] notifyIfNewerVersion error: $e');
      return false;
    }
  }

  Future<String?> _fetchLatestReadyVersion() async {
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

  Future<void> _showNotification(String version) async {
    const androidDetails = AndroidNotificationDetails(
      'wallet_ai_updates_v2',
      'Actualizaciones de WalletAI',
      channelDescription: 'Avisos cuando hay una nueva versión de WalletAI',
      importance: Importance.high,
      priority: Priority.high,
      icon: '@mipmap/ic_launcher',
      actions: [
        AndroidNotificationAction(
          'open_update_walletai',
          '⬇️ Ver actualización',
          showsUserInterface: true,
        ),
      ],
    );
    const details = NotificationDetails(android: androidDetails);
    await _notifications.show(
      _notifId,
      '💰 Nueva versión de WalletAI ($version)',
      'WalletAI $version está lista. Toca para abrir y actualizar.',
      details,
      payload: 'update_walletai',
    );
  }
}
