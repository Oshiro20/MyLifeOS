import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

class AiQuotaInfo {
  final bool unlimited;
  final int textUsed;
  final int? textLimit;
  final int? textRemaining;
  final int mediaUsed;
  final int? mediaLimit;
  final int? mediaRemaining;
  final int tiktokUsed;
  final int? tiktokLimit;
  final int? tiktokRemaining;
  final String? resetsAt;

  const AiQuotaInfo({
    this.unlimited = false,
    this.textUsed = 0,
    this.textLimit,
    this.textRemaining,
    this.mediaUsed = 0,
    this.mediaLimit,
    this.mediaRemaining,
    this.tiktokUsed = 0,
    this.tiktokLimit,
    this.tiktokRemaining,
    this.resetsAt,
  });

  factory AiQuotaInfo.fromJson(Map<String, dynamic> json) {
    return AiQuotaInfo(
      unlimited: json['unlimited'] == true,
      textUsed: (json['textUsed'] as num?)?.toInt() ?? 0,
      textLimit: (json['textLimit'] as num?)?.toInt(),
      textRemaining: (json['textRemaining'] as num?)?.toInt(),
      mediaUsed: (json['mediaUsed'] as num?)?.toInt() ?? 0,
      mediaLimit: (json['mediaLimit'] as num?)?.toInt(),
      mediaRemaining: (json['mediaRemaining'] as num?)?.toInt(),
      tiktokUsed: (json['tiktokUsed'] as num?)?.toInt() ?? 0,
      tiktokLimit: (json['tiktokLimit'] as num?)?.toInt(),
      tiktokRemaining: (json['tiktokRemaining'] as num?)?.toInt(),
      resetsAt: json['resetsAt'] as String?,
    );
  }
}

class RemoteBetaConfig {
  final bool aiEnabled;
  final bool tiktokImportEnabled;
  final bool cloudPhotosEnabled;
  final bool registrationOpen;
  final bool inviteOnly;
  final String minMyLifeOSVersion;
  final String minWalletAIVersion;
  final String? notice;

  const RemoteBetaConfig({
    this.aiEnabled = true,
    this.tiktokImportEnabled = true,
    this.cloudPhotosEnabled = false,
    this.registrationOpen = true,
    this.inviteOnly = false,
    this.minMyLifeOSVersion = '3.14.2',
    this.minWalletAIVersion = '1.8.3',
    this.notice,
  });

  factory RemoteBetaConfig.fromJson(Map<String, dynamic>? json) {
    if (json == null) return const RemoteBetaConfig();
    return RemoteBetaConfig(
      aiEnabled: json['aiEnabled'] != false,
      tiktokImportEnabled: json['tiktokImportEnabled'] != false,
      cloudPhotosEnabled: json['cloudPhotosEnabled'] == true,
      registrationOpen: json['registrationOpen'] != false,
      inviteOnly: json['inviteOnly'] == true,
      minMyLifeOSVersion:
          (json['minMyLifeOSVersion'] ?? '3.14.2').toString().trim(),
      minWalletAIVersion:
          (json['minWalletAIVersion'] ?? '1.8.3').toString().trim(),
      notice: json['notice']?.toString().trim().isNotEmpty == true
          ? json['notice'].toString().trim()
          : null,
    );
  }
}

class MyLifeOSCloudBackupMeta {
  final bool exists;
  final String? deviceId;
  final String? deviceName;
  final int schemaVersion;
  final bool includesPhotos;
  final String? checksum;
  final int sizeBytes;
  final String? updatedAt;

  const MyLifeOSCloudBackupMeta({
    required this.exists,
    this.deviceId,
    this.deviceName,
    this.schemaVersion = 16,
    this.includesPhotos = false,
    this.checksum,
    this.sizeBytes = 0,
    this.updatedAt,
  });

  factory MyLifeOSCloudBackupMeta.fromJson(Map<String, dynamic>? json) {
    if (json == null || json['exists'] != true) {
      return const MyLifeOSCloudBackupMeta(exists: false);
    }
    return MyLifeOSCloudBackupMeta(
      exists: true,
      deviceId: json['deviceId'] as String?,
      deviceName: json['deviceName'] as String?,
      schemaVersion: (json['schemaVersion'] as num?)?.toInt() ?? 16,
      includesPhotos: json['includesPhotos'] == true,
      checksum: json['checksum'] as String?,
      sizeBytes: (json['sizeBytes'] as num?)?.toInt() ?? 0,
      updatedAt: json['updatedAt'] as String?,
    );
  }
}

/// Cliente seguro para conectar MyLifeOS con el backend unificado en Render.
///
/// Gestiona:
/// - Cuenta única del Ecosistema (WalletAI + MyLifeOS): login, registro, edición de perfil,
///   cambio de contraseña y recuperación (clave de recuperación + correo vinculado).
/// - Backup en la nube específico de MyLifeOS (`/api/mylifeos/backup/*`).
/// - Lectura del resumen enriquecido publicado por WalletAI (`GET /api/ecosystem/summary`).
/// - Envío de transacciones pendientes hacia WalletAI (`POST /api/ecosystem/pending-transactions`).
/// - Proxy de IA (`POST /api/ai/generate`).
class WalletCloudService {
  static const String defaultApiBaseUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: 'https://api-gastos-6iri.onrender.com/api',
  );

  static const _tokenKey = 'walletai_cloud_token';
  static const _usernameKey = 'walletai_cloud_username';
  static const _displayNameKey = 'walletai_cloud_display_name';
  static const _emailKey = 'walletai_cloud_email';
  static const _hasRecoveryKeyPref = 'walletai_cloud_has_recovery_key';
  static const _baseUrlKey = 'walletai_cloud_base_url';
  static const _deviceIdPrefKey = 'mylifeos_cloud_device_id';
  static const _serverUpdatedAtPrefKey = 'mylifeos_cloud_backup_updated_at';
  static const _lastCloudSyncedPrefKey = 'mylifeos_cloud_backup_last_synced';
  static const _lastCloudChecksumPrefKey = 'mylifeos_cloud_backup_checksum';
  static const _lastCloudContentChecksumPrefKey =
      'mylifeos_cloud_backup_content_checksum';
  static const _cfCooldownUntilPrefKey = 'mylifeos_cf_cooldown_until';
  static const _remoteConfigCachePrefKey = 'mylifeos_remote_config_json';
  static const _remoteConfigFetchedAtPrefKey =
      'mylifeos_remote_config_fetched_at';

  static String? _lastAiErrorMessage;
  static String? get lastAiErrorMessage => _lastAiErrorMessage;

  static const _cfChallengeMessage =
      'La nube está aplicando protección antiabuso. Espera unos minutos antes de reintentar.';

  static const _storage = FlutterSecureStorage();
  static final _jitterRandom = Random();
  static DateTime? _lastAwakeAt;
  static Future<({bool ok, String? errorMessage})>? _activeWarmUp;

  /// Devuelve el tiempo restante de cooldown por protección antiabuso de Cloudflare,
  /// o `null` si no hay cooldown activo.
  static Future<Duration?> getCloudflareCooldownRemaining() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final iso = prefs.getString(_cfCooldownUntilPrefKey);
      if (iso == null || iso.isEmpty) return null;
      final until = DateTime.tryParse(iso);
      if (until == null) {
        await prefs.remove(_cfCooldownUntilPrefKey);
        return null;
      }
      final remaining = until.difference(DateTime.now());
      if (remaining <= Duration.zero) {
        await prefs.remove(_cfCooldownUntilPrefKey);
        return null;
      }
      return remaining;
    } catch (_) {
      return null;
    }
  }

  static String formatCooldownMessage(Duration remaining) {
    final mins = remaining.inMinutes + 1;
    return 'La nube está aplicando protección antiabuso. Espera aprox. $mins min antes de reintentar.';
  }

  static Future<String?> getLastCloudChecksum() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getString(_lastCloudChecksumPrefKey);
    } catch (_) {
      return null;
    }
  }

  static Future<String?> getLastCloudContentChecksum() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getString(_lastCloudContentChecksumPrefKey);
    } catch (_) {
      return null;
    }
  }

  static Future<void> saveLastCloudContentChecksum(String checksum) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_lastCloudContentChecksumPrefKey, checksum);
    } catch (_) {}
  }

  static bool _isCloudflareChallenge(http.Response response) {
    final cfMitigated =
        (response.headers['cf-mitigated'] ?? '').toLowerCase();
    if (cfMitigated.contains('challenge')) return true;

    if (response.statusCode == 429) {
      final contentType =
          (response.headers['content-type'] ?? '').toLowerCase();
      if (contentType.contains('text/html')) return true;
      final preview = utf8
          .decode(response.bodyBytes.take(512).toList(), allowMalformed: true)
          .toLowerCase();
      if (preview.contains('<!doctype html') ||
          preview.contains('<html') ||
          preview.contains('just a moment')) {
        return true;
      }
    }
    return false;
  }

  static Duration? _parseRetryAfter(http.Response response) {
    final raw = response.headers['retry-after']?.trim();
    if (raw == null || raw.isEmpty) return null;
    final seconds = int.tryParse(raw);
    if (seconds != null && seconds > 0) {
      return Duration(seconds: seconds);
    }
    try {
      final target = HttpDate.parse(raw);
      final diff = target.difference(DateTime.now().toUtc());
      if (diff > Duration.zero) return diff;
    } catch (_) {}
    return null;
  }

  static Future<void> _recordCloudflareCooldown(http.Response response) async {
    try {
      final retryAfter = _parseRetryAfter(response);
      var cooldown = const Duration(minutes: 10);
      if (retryAfter != null && retryAfter > cooldown) {
        cooldown = retryAfter;
      }
      if (cooldown > const Duration(minutes: 30)) {
        cooldown = const Duration(minutes: 30);
      }
      final until = DateTime.now().add(cooldown);
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_cfCooldownUntilPrefKey, until.toIso8601String());
      _lastAwakeAt = null;
    } catch (_) {}
  }

  /// Despierta la instancia de Render consultando `GET /health` antes de operar.
  /// Usa single-flight para evitar ráfagas simultáneas.
  static Future<({bool ok, String? errorMessage})> ensureServerAwake({
    int maxAttempts = 15,
  }) async {
    final cooldown = await getCloudflareCooldownRemaining();
    if (cooldown != null) {
      return (ok: false, errorMessage: formatCooldownMessage(cooldown));
    }
    if (_lastAwakeAt != null &&
        DateTime.now().difference(_lastAwakeAt!) < const Duration(minutes: 5)) {
      return (ok: true, errorMessage: null);
    }
    if (_activeWarmUp != null) {
      return _activeWarmUp!;
    }

    final future = _doEnsureServerAwake(maxAttempts: maxAttempts);
    _activeWarmUp = future;
    try {
      return await future;
    } finally {
      if (identical(_activeWarmUp, future)) {
        _activeWarmUp = null;
      }
    }
  }

  static Future<({bool ok, String? errorMessage})> _doEnsureServerAwake({
    required int maxAttempts,
  }) async {
    try {
      final baseUrl = await getBaseUrl();
      final uri = Uri.parse(baseUrl);
      final healthUri = Uri.parse('${uri.origin}/health');

      for (var i = 0; i < maxAttempts; i++) {
        try {
          final r =
              await http.get(healthUri).timeout(const Duration(seconds: 15));
          if (r.statusCode == 200) {
            _lastAwakeAt = DateTime.now();
            return (ok: true, errorMessage: null);
          }
          if (_isCloudflareChallenge(r) || r.statusCode == 429) {
            await _recordCloudflareCooldown(r);
            return (ok: false, errorMessage: _cfChallengeMessage);
          }
          if (i < maxAttempts - 1) {
            final retryAfter = _parseRetryAfter(r);
            final delay = retryAfter != null
                ? Duration(seconds: retryAfter.inSeconds.clamp(2, 60))
                : Duration(seconds: 3 + i);
            await Future.delayed(delay);
          }
        } catch (_) {
          if (i < maxAttempts - 1) {
            await Future.delayed(Duration(seconds: 3 + i));
          }
        }
      }
      return (
        ok: false,
        errorMessage:
            'El servidor en la nube está tardando en despertar. Inténtalo nuevamente en unos minutos.',
      );
    } catch (e) {
      return (
        ok: false,
        errorMessage: 'No se pudo conectar con la nube: $e',
      );
    }
  }

  /// Ejecuta una petición HTTP con backoff exponencial + jitter solo para 502/503/504.
  /// Nunca reintenta en 429 / Cloudflare challenge ni en errores 4xx.
  static Future<http.Response> _sendWithRetry(
    Future<http.Response> Function() requestFn, {
    int maxRetries = 3,
  }) async {
    const backoffSeconds = [5, 15, 45];
    late http.Response response;
    for (var attempt = 0; attempt <= maxRetries; attempt++) {
      response = await requestFn();
      if (response.statusCode >= 200 && response.statusCode < 300) {
        _lastAwakeAt = DateTime.now();
        return response;
      }
      if (_isCloudflareChallenge(response) || response.statusCode == 429) {
        await _recordCloudflareCooldown(response);
        return response;
      }
      final isTransientGateway = response.statusCode == 502 ||
          response.statusCode == 503 ||
          response.statusCode == 504;
      if (!isTransientGateway || attempt >= maxRetries) {
        return response;
      }
      final retryAfter = _parseRetryAfter(response);
      final baseSec = backoffSeconds[
          attempt < backoffSeconds.length ? attempt : backoffSeconds.length - 1];
      final jitterMs = _jitterRandom.nextInt(2500);
      final wait = retryAfter != null
          ? Duration(
              milliseconds:
                  (retryAfter.inSeconds.clamp(2, 60) * 1000) + jitterMs,
            )
          : Duration(seconds: baseSec, milliseconds: jitterMs);
      await Future.delayed(wait);
    }
    return response;
  }

  static Future<String> getBaseUrl() async {
    try {
      final custom = await _storage.read(key: _baseUrlKey);
      if (custom != null && custom.trim().isNotEmpty) {
        return custom.trim().replaceAll(RegExp(r'/+$'), '');
      }
    } catch (_) {}
    return defaultApiBaseUrl.replaceAll(RegExp(r'/+$'), '');
  }

  static Future<({String deviceId, String deviceName})>
      getOrCreateDeviceIdentity() async {
    final prefs = await SharedPreferences.getInstance();
    var deviceId = prefs.getString(_deviceIdPrefKey);
    if (deviceId == null || deviceId.isEmpty) {
      deviceId = const Uuid().v4();
      await prefs.setString(_deviceIdPrefKey, deviceId);
    }
    final platformName = Platform.isAndroid
        ? 'Android'
        : Platform.isIOS
            ? 'iOS'
            : Platform.operatingSystem;
    final host = Platform.localHostname.trim();
    final deviceName = host.isNotEmpty && host.toLowerCase() != 'localhost'
        ? '$platformName ($host)'
        : '$platformName MyLifeOS';
    return (deviceId: deviceId, deviceName: deviceName);
  }

  static Future<void> _saveProfileMeta(Map<String, dynamic>? userMap) async {
    if (userMap == null) return;
    final username = userMap['username'] as String?;
    if (username != null && username.isNotEmpty) {
      await _storage.write(key: _usernameKey, value: username);
    }
    final displayName = userMap['displayName'] as String?;
    if (displayName != null && displayName.trim().isNotEmpty) {
      await _storage.write(key: _displayNameKey, value: displayName.trim());
    } else {
      await _storage.delete(key: _displayNameKey);
    }
    final email = userMap['email'] as String?;
    if (email != null && email.trim().isNotEmpty) {
      await _storage.write(key: _emailKey, value: email.trim());
    } else {
      await _storage.delete(key: _emailKey);
    }
    if (userMap.containsKey('hasRecoveryKey')) {
      await _storage.write(
        key: _hasRecoveryKeyPref,
        value: userMap['hasRecoveryKey'] == true ? 'true' : 'false',
      );
    }
  }

  static Future<
      ({
        String? token,
        String? username,
        String? displayName,
        String? email,
        bool hasRecoveryKey,
        String? serverUpdatedAt,
        String? lastCloudSyncedAt,
      })> getSession() async {
    try {
      final token = await _storage.read(key: _tokenKey);
      final username = await _storage.read(key: _usernameKey);
      final displayName = await _storage.read(key: _displayNameKey);
      final email = await _storage.read(key: _emailKey);
      final hasKeyRaw = await _storage.read(key: _hasRecoveryKeyPref);
      final prefs = await SharedPreferences.getInstance();
      return (
        token: token,
        username: username,
        displayName: displayName,
        email: email,
        hasRecoveryKey: hasKeyRaw == 'true',
        serverUpdatedAt: prefs.getString(_serverUpdatedAtPrefKey),
        lastCloudSyncedAt: prefs.getString(_lastCloudSyncedPrefKey),
      );
    } catch (_) {
      return (
        token: null,
        username: null,
        displayName: null,
        email: null,
        hasRecoveryKey: false,
        serverUpdatedAt: null,
        lastCloudSyncedAt: null,
      );
    }
  }

  static Future<bool> isSignedIn() async {
    final session = await getSession();
    return session.token != null && session.token!.isNotEmpty;
  }

  static Future<void> signOut() async {
    try {
      await _storage.delete(key: _tokenKey);
      await _storage.delete(key: _usernameKey);
      await _storage.delete(key: _displayNameKey);
      await _storage.delete(key: _emailKey);
      await _storage.delete(key: _hasRecoveryKeyPref);
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_serverUpdatedAtPrefKey);
      await prefs.remove(_lastCloudSyncedPrefKey);
      await prefs.remove(_lastCloudChecksumPrefKey);
      await prefs.remove(_lastCloudContentChecksumPrefKey);
      await prefs.remove(_cfCooldownUntilPrefKey);
    } catch (_) {}
  }

  /// Inicia sesión o registra la Cuenta única del Ecosistema (WalletAI + MyLifeOS).
  static Future<
      ({
        bool success,
        String message,
        String? username,
        String? recoveryKey,
        MyLifeOSCloudBackupMeta? myLifeOSBackup,
      })> authenticate({
    required String username,
    required String password,
    bool isRegister = false,
    String? displayName,
    String? email,
    String? inviteCode,
  }) async {
    try {
      final baseUrl = await getBaseUrl();
      final endpoint = isRegister ? 'auth/register' : 'auth/login';
      final response = await http
          .post(
            Uri.parse('$baseUrl/$endpoint'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({
              'username': username.trim(),
              'password': password,
              if (isRegister &&
                  displayName != null &&
                  displayName.trim().isNotEmpty)
                'displayName': displayName.trim(),
              if (isRegister && email != null && email.trim().isNotEmpty)
                'email': email.trim(),
              if (isRegister &&
                  inviteCode != null &&
                  inviteCode.trim().isNotEmpty)
                'inviteCode': inviteCode.trim().toUpperCase(),
            }),
          )
          .timeout(const Duration(seconds: 35));

      final body = _tryDecodeMap(response.bodyBytes);

      if (response.statusCode >= 200 && response.statusCode < 300) {
        final token = body?['token'] as String?;
        final userMap = body?['user'] as Map<String, dynamic>?;
        final resolvedUser = userMap?['username'] as String? ?? username.trim();
        if (token != null && token.isNotEmpty) {
          await _storage.write(key: _tokenKey, value: token);
          await _saveProfileMeta(userMap ?? {'username': resolvedUser});
        }
        final backupMeta = MyLifeOSCloudBackupMeta.fromJson(
          body?['myLifeOSBackup'] as Map<String, dynamic>?,
        );
        return (
          success: true,
          message: isRegister
              ? 'Cuenta del ecosistema creada y vinculada'
              : 'Sesión iniciada en tu cuenta del ecosistema',
          username: resolvedUser,
          recoveryKey: body?['recoveryKey'] as String?,
          myLifeOSBackup: backupMeta,
        );
      }

      return (
        success: false,
        message: _friendlyErrorMessage(response.statusCode, body),
        username: null,
        recoveryKey: null,
        myLifeOSBackup: null,
      );
    } catch (e) {
      return (
        success: false,
        message: 'Error conectando con la nube: $e',
        username: null,
        recoveryKey: null,
        myLifeOSBackup: null,
      );
    }
  }

  /// Sincroniza los datos del perfil (y metadatos del último backup) desde el servidor (`GET /api/auth/me`).
  static Future<
      ({
        bool success,
        String message,
        MyLifeOSCloudBackupMeta? myLifeOSBackup,
      })> fetchProfile() async {
    final session = await getSession();
    if (session.token == null || session.token!.isEmpty) {
      return (
        success: false,
        message: 'No hay sesión activa.',
        myLifeOSBackup: null,
      );
    }
    final cooldown = await getCloudflareCooldownRemaining();
    if (cooldown != null) {
      return (
        success: false,
        message: formatCooldownMessage(cooldown),
        myLifeOSBackup: null,
      );
    }
    try {
      final baseUrl = await getBaseUrl();
      final response = await _sendWithRetry(
        () => http
            .get(
              Uri.parse('$baseUrl/auth/me'),
              headers: {'Authorization': 'Bearer ${session.token}'},
            )
            .timeout(const Duration(seconds: 25)),
        maxRetries: 2,
      );
      if (response.statusCode == 401) {
        await signOut();
        return (
          success: false,
          message: 'Sesión expirada.',
          myLifeOSBackup: null,
        );
      }
      final body = _tryDecodeMap(response.bodyBytes);
      if (response.statusCode == 200) {
        await _saveProfileMeta(body?['user'] as Map<String, dynamic>?);
        final backupMeta = MyLifeOSCloudBackupMeta.fromJson(
          body?['myLifeOSBackup'] as Map<String, dynamic>?,
        );
        if (backupMeta.exists &&
            backupMeta.checksum != null &&
            backupMeta.checksum!.isNotEmpty) {
          final prefs = await SharedPreferences.getInstance();
          await prefs.setString(_lastCloudChecksumPrefKey, backupMeta.checksum!);
        }
        return (
          success: true,
          message: 'OK',
          myLifeOSBackup: backupMeta,
        );
      }
      return (
        success: false,
        message: _friendlyErrorMessage(
          response.statusCode,
          body,
          response: response,
        ),
        myLifeOSBackup: null,
      );
    } catch (e) {
      return (
        success: false,
        message: 'Error consultando perfil: $e',
        myLifeOSBackup: null,
      );
    }
  }

  /// Edita nombre visible, correo vinculado y/o @usuario.
  static Future<({bool success, String message})> updateProfile({
    String? displayName,
    String? email,
    String? username,
    String? currentPassword,
  }) async {
    final session = await getSession();
    if (session.token == null || session.token!.isEmpty) {
      return (success: false, message: 'Inicia sesión primero.');
    }
    try {
      final baseUrl = await getBaseUrl();
      final payload = <String, dynamic>{};
      if (displayName != null) payload['displayName'] = displayName.trim();
      if (email != null) payload['email'] = email.trim();
      if (username != null) payload['username'] = username.trim();
      if (currentPassword != null && currentPassword.isNotEmpty) {
        payload['currentPassword'] = currentPassword;
      }

      final response = await http
          .patch(
            Uri.parse('$baseUrl/auth/profile'),
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer ${session.token}',
            },
            body: jsonEncode(payload),
          )
          .timeout(const Duration(seconds: 30));

      final body = _tryDecodeMap(response.bodyBytes);
      if (response.statusCode == 401) {
        await signOut();
        return (success: false, message: 'Tu sesión expiró.');
      }
      if (response.statusCode == 200) {
        final newToken = body?['token'] as String?;
        if (newToken != null && newToken.isNotEmpty) {
          await _storage.write(key: _tokenKey, value: newToken);
        }
        await _saveProfileMeta(body?['user'] as Map<String, dynamic>?);
        return (
          success: true,
          message:
              (body?['message'] ?? 'Perfil actualizado correctamente').toString(),
        );
      }
      return (
        success: false,
        message: _friendlyErrorMessage(response.statusCode, body),
      );
    } catch (e) {
      return (success: false, message: 'Error actualizando perfil: $e');
    }
  }

  /// Cambia la contraseña de la cuenta.
  static Future<({bool success, String message})> changePassword({
    required String currentPassword,
    required String newPassword,
  }) async {
    final session = await getSession();
    if (session.token == null || session.token!.isEmpty) {
      return (success: false, message: 'Inicia sesión primero.');
    }
    try {
      final baseUrl = await getBaseUrl();
      final response = await http
          .post(
            Uri.parse('$baseUrl/auth/change-password'),
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer ${session.token}',
            },
            body: jsonEncode({
              'currentPassword': currentPassword,
              'newPassword': newPassword,
            }),
          )
          .timeout(const Duration(seconds: 30));
      final body = _tryDecodeMap(response.bodyBytes);
      if (response.statusCode == 200) {
        final newToken = body?['token'] as String?;
        if (newToken != null && newToken.isNotEmpty) {
          await _storage.write(key: _tokenKey, value: newToken);
        }
        return (
          success: true,
          message: (body?['message'] ?? 'Contraseña actualizada').toString(),
        );
      }
      return (
        success: false,
        message: _friendlyErrorMessage(
          response.statusCode,
          body,
          response: response,
        ),
      );
    } catch (e) {
      return (success: false, message: 'Error cambiando contraseña: $e');
    }
  }

  /// Cierra todas las demás sesiones activas manteniendo la sesión actual con nuevo JWT.
  static Future<({bool success, String message})> logoutAllSessions() async {
    final session = await getSession();
    if (session.token == null || session.token!.isEmpty) {
      return (success: false, message: 'Inicia sesión primero.');
    }
    try {
      final baseUrl = await getBaseUrl();
      final response = await http
          .post(
            Uri.parse('$baseUrl/auth/logout-all'),
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer ${session.token}',
            },
          )
          .timeout(const Duration(seconds: 30));
      final body = _tryDecodeMap(response.bodyBytes);
      if (response.statusCode == 401) {
        await signOut();
        return (success: false, message: 'Tu sesión expiró.');
      }
      if (response.statusCode == 200) {
        final newToken = body?['token'] as String?;
        if (newToken != null && newToken.isNotEmpty) {
          await _storage.write(key: _tokenKey, value: newToken);
        }
        return (
          success: true,
          message: (body?['message'] ?? 'Demás sesiones cerradas.').toString(),
        );
      }
      return (
        success: false,
        message: _friendlyErrorMessage(
          response.statusCode,
          body,
          response: response,
        ),
      );
    } catch (e) {
      return (success: false, message: 'Error cerrando sesiones: $e');
    }
  }

  /// Elimina permanentemente la cuenta y todos los datos en la nube (`DELETE /api/auth/account`).
  static Future<({bool success, String message})> deleteAccount({
    required String currentPassword,
  }) async {
    final session = await getSession();
    if (session.token == null || session.token!.isEmpty) {
      return (success: false, message: 'Inicia sesión primero.');
    }
    try {
      final baseUrl = await getBaseUrl();
      final response = await http
          .delete(
            Uri.parse('$baseUrl/auth/account'),
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer ${session.token}',
            },
            body: jsonEncode({'currentPassword': currentPassword}),
          )
          .timeout(const Duration(seconds: 30));
      final body = _tryDecodeMap(response.bodyBytes);
      if (response.statusCode == 200) {
        await signOut();
        return (
          success: true,
          message: (body?['message'] ?? 'Cuenta eliminada permanentemente.')
              .toString(),
        );
      }
      return (
        success: false,
        message: _friendlyErrorMessage(
          response.statusCode,
          body,
          response: response,
        ),
      );
    } catch (e) {
      return (success: false, message: 'Error eliminando cuenta: $e');
    }
  }

  /// Consulta `GET /api/config` con caché TTL de 10 minutos y defaults seguros offline.
  static Future<RemoteBetaConfig> fetchRemoteConfig({
    bool forceRefresh = false,
  }) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final cachedJson = prefs.getString(_remoteConfigCachePrefKey);
      final fetchedIso = prefs.getString(_remoteConfigFetchedAtPrefKey);
      if (!forceRefresh && cachedJson != null && fetchedIso != null) {
        final fetchedAt = DateTime.tryParse(fetchedIso);
        if (fetchedAt != null &&
            DateTime.now().difference(fetchedAt) <
                const Duration(minutes: 10)) {
          final decoded = jsonDecode(cachedJson);
          if (decoded is Map<String, dynamic>) {
            return RemoteBetaConfig.fromJson(decoded);
          }
        }
      }

      final cooldown = await getCloudflareCooldownRemaining();
      if (cooldown == null) {
        final baseUrl = await getBaseUrl();
        final response = await http
            .get(Uri.parse('$baseUrl/config'))
            .timeout(const Duration(seconds: 12));
        if (response.statusCode == 200) {
          final body = _tryDecodeMap(response.bodyBytes);
          if (body != null) {
            await prefs.setString(_remoteConfigCachePrefKey, jsonEncode(body));
            await prefs.setString(
              _remoteConfigFetchedAtPrefKey,
              DateTime.now().toIso8601String(),
            );
            return RemoteBetaConfig.fromJson(body);
          }
        }
      }

      if (cachedJson != null) {
        final decoded = jsonDecode(cachedJson);
        if (decoded is Map<String, dynamic>) {
          return RemoteBetaConfig.fromJson(decoded);
        }
      }
    } catch (_) {}
    return const RemoteBetaConfig();
  }

  /// Consulta el uso y límite diario de IA para la cuenta actual (`GET /api/ai/quota`).
  static Future<AiQuotaInfo?> fetchAiQuota() async {
    final session = await getSession();
    if (session.token == null || session.token!.isEmpty) return null;
    final cooldown = await getCloudflareCooldownRemaining();
    if (cooldown != null) return null;
    try {
      final baseUrl = await getBaseUrl();
      final response = await http
          .get(
            Uri.parse('$baseUrl/ai/quota'),
            headers: {'Authorization': 'Bearer ${session.token}'},
          )
          .timeout(const Duration(seconds: 15));
      if (response.statusCode == 200) {
        final body = _tryDecodeMap(response.bodyBytes);
        if (body != null) return AiQuotaInfo.fromJson(body);
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  /// Envía feedback de beta al backend (`POST /api/feedback`) sin datos sensibles.
  static Future<({bool success, String message})> sendBetaFeedback({
    required String message,
    required String appVersion,
    String? deviceModel,
  }) async {
    final session = await getSession();
    if (session.token == null || session.token!.isEmpty) {
      return (
        success: false,
        message: 'Inicia sesión en tu Cuenta del Ecosistema para enviar feedback.',
      );
    }
    try {
      final baseUrl = await getBaseUrl();
      final response = await http
          .post(
            Uri.parse('$baseUrl/feedback'),
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer ${session.token}',
            },
            body: jsonEncode({
              'app': 'mylifeos',
              'appVersion': appVersion,
              if (deviceModel != null) 'deviceModel': deviceModel,
              'message': message.trim(),
            }),
          )
          .timeout(const Duration(seconds: 20));
      final body = _tryDecodeMap(response.bodyBytes);
      if (response.statusCode >= 200 && response.statusCode < 300) {
        return (
          success: true,
          message: (body?['message'] ?? 'Gracias por tu reporte.').toString(),
        );
      }
      return (
        success: false,
        message: _friendlyErrorMessage(
          response.statusCode,
          body,
          response: response,
        ),
      );
    } catch (e) {
      return (success: false, message: 'Error enviando feedback: $e');
    }
  }

  /// Resuelve un enlace de video de receta a través del proxy autenticado (`/api/cocina/import-url`).
  static Future<
      ({
        bool success,
        String? caption,
        String? videoUrl,
        String? allowedHost,
        String? errorMessage,
      })> importRecipeUrl(String url) async {
    final session = await getSession();
    if (session.token == null || session.token!.isEmpty) {
      return (
        success: false,
        caption: null,
        videoUrl: null,
        allowedHost: null,
        errorMessage:
            'Inicia sesión en tu Cuenta del Ecosistema para importar videos automáticamente.',
      );
    }
    final cooldown = await getCloudflareCooldownRemaining();
    if (cooldown != null) {
      return (
        success: false,
        caption: null,
        videoUrl: null,
        allowedHost: null,
        errorMessage: formatCooldownMessage(cooldown),
      );
    }
    try {
      final baseUrl = await getBaseUrl();
      final response = await _sendWithRetry(
        () => http
            .post(
              Uri.parse('$baseUrl/cocina/import-url'),
              headers: {
                'Content-Type': 'application/json',
                'Authorization': 'Bearer ${session.token}',
              },
              body: jsonEncode({'url': url}),
            )
            .timeout(const Duration(seconds: 30)),
        maxRetries: 1,
      );
      if (response.statusCode == 401) {
        await signOut();
        return (
          success: false,
          caption: null,
          videoUrl: null,
          allowedHost: null,
          errorMessage: 'Tu sesión expiró. Inicia sesión nuevamente.',
        );
      }
      final body = _tryDecodeMap(response.bodyBytes);
      if (response.statusCode == 200 && body != null) {
        return (
          success: true,
          caption: body['caption'] as String?,
          videoUrl: body['videoUrl'] as String?,
          allowedHost: body['allowedHost'] as String?,
          errorMessage: null,
        );
      }
      return (
        success: false,
        caption: null,
        videoUrl: null,
        allowedHost: null,
        errorMessage: _friendlyErrorMessage(
          response.statusCode,
          body,
          response: response,
        ),
      );
    } catch (e) {
      return (
        success: false,
        caption: null,
        videoUrl: null,
        allowedHost: null,
        errorMessage: 'Error consultando enlace de video: $e',
      );
    }
  }

  /// Genera o regenera la clave de recuperación (requiere contraseña actual).
  static Future<({bool success, String message, String? recoveryKey})>
      regenerateRecoveryKey({required String currentPassword}) async {
    final session = await getSession();
    if (session.token == null || session.token!.isEmpty) {
      return (
        success: false,
        message: 'Inicia sesión primero.',
        recoveryKey: null,
      );
    }
    try {
      final baseUrl = await getBaseUrl();
      final response = await http
          .post(
            Uri.parse('$baseUrl/auth/recovery-key/regenerate'),
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer ${session.token}',
            },
            body: jsonEncode({'currentPassword': currentPassword}),
          )
          .timeout(const Duration(seconds: 30));
      final body = _tryDecodeMap(response.bodyBytes);
      if (response.statusCode == 200) {
        await _storage.write(key: _hasRecoveryKeyPref, value: 'true');
        return (
          success: true,
          message: (body?['message'] ?? 'Clave generada').toString(),
          recoveryKey: body?['recoveryKey'] as String?,
        );
      }
      return (
        success: false,
        message: _friendlyErrorMessage(response.statusCode, body),
        recoveryKey: null,
      );
    } catch (e) {
      return (
        success: false,
        message: 'Error generando clave de recuperación: $e',
        recoveryKey: null,
      );
    }
  }

  /// Restablece contraseña olvidada usando usuario/correo + clave de recuperación.
  static Future<({bool success, String message, String? username})>
      recoverPassword({
    required String identifier,
    required String recoveryKey,
    required String newPassword,
  }) async {
    try {
      final baseUrl = await getBaseUrl();
      final response = await http
          .post(
            Uri.parse('$baseUrl/auth/recover-password'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({
              'identifier': identifier.trim(),
              'recoveryKey': recoveryKey.trim(),
              'newPassword': newPassword,
            }),
          )
          .timeout(const Duration(seconds: 30));
      final body = _tryDecodeMap(response.bodyBytes);
      if (response.statusCode == 200) {
        return (
          success: true,
          message: (body?['message'] ?? 'Contraseña restablecida').toString(),
          username: body?['username'] as String?,
        );
      }
      return (
        success: false,
        message: _friendlyErrorMessage(response.statusCode, body),
        username: null,
      );
    } catch (e) {
      return (
        success: false,
        message: 'Error recuperando contraseña: $e',
        username: null,
      );
    }
  }

  /// Recupera el nombre de usuario usando correo vinculado + contraseña o clave.
  static Future<
      ({
        bool success,
        String message,
        String? username,
        String? displayName,
      })> recoverUsername({
    required String email,
    String? password,
    String? recoveryKey,
  }) async {
    try {
      final baseUrl = await getBaseUrl();
      final response = await http
          .post(
            Uri.parse('$baseUrl/auth/recover-username'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({
              'email': email.trim(),
              if (password != null && password.isNotEmpty) 'password': password,
              if (recoveryKey != null && recoveryKey.trim().isNotEmpty)
                'recoveryKey': recoveryKey.trim(),
            }),
          )
          .timeout(const Duration(seconds: 30));
      final body = _tryDecodeMap(response.bodyBytes);
      if (response.statusCode == 200) {
        return (
          success: true,
          message: 'Usuario encontrado: ${body?['username']}',
          username: body?['username'] as String?,
          displayName: body?['displayName'] as String?,
        );
      }
      return (
        success: false,
        message: _friendlyErrorMessage(response.statusCode, body),
        username: null,
        displayName: null,
      );
    } catch (e) {
      return (
        success: false,
        message: 'Error recuperando usuario: $e',
        username: null,
        displayName: null,
      );
    }
  }

  // ── BACKUP EN LA NUBE DE MYLIFEOS ───────────────────────────────────────────

  static Future<
      ({
        bool success,
        String message,
        MyLifeOSCloudBackupMeta? latestBackup,
      })> fetchMyLifeOSBackupStatus() async {
    final session = await getSession();
    if (session.token == null || session.token!.isEmpty) {
      return (
        success: false,
        message: 'No hay sesión activa.',
        latestBackup: null,
      );
    }
    final cooldown = await getCloudflareCooldownRemaining();
    if (cooldown != null) {
      return (
        success: false,
        message: formatCooldownMessage(cooldown),
        latestBackup: null,
      );
    }
    try {
      final baseUrl = await getBaseUrl();
      final response = await _sendWithRetry(
        () => http
            .get(
              Uri.parse('$baseUrl/mylifeos/backup/status'),
              headers: {'Authorization': 'Bearer ${session.token}'},
            )
            .timeout(const Duration(seconds: 30)),
        maxRetries: 2,
      );
      if (response.statusCode == 401) {
        await signOut();
        return (
          success: false,
          message: 'Sesión expirada.',
          latestBackup: null,
        );
      }
      final body = _tryDecodeMap(response.bodyBytes);
      if (response.statusCode == 200) {
        final latest = MyLifeOSCloudBackupMeta.fromJson(
          body?['latestBackup'] as Map<String, dynamic>?,
        );
        if (latest.exists &&
            latest.checksum != null &&
            latest.checksum!.isNotEmpty) {
          final prefs = await SharedPreferences.getInstance();
          await prefs.setString(_lastCloudChecksumPrefKey, latest.checksum!);
        }
        return (
          success: true,
          message: 'OK',
          latestBackup: latest,
        );
      }
      return (
        success: false,
        message: _friendlyErrorMessage(
          response.statusCode,
          body,
          response: response,
        ),
        latestBackup: null,
      );
    } catch (e) {
      return (
        success: false,
        message: 'Error consultando respaldo en la nube: $e',
        latestBackup: null,
      );
    }
  }

  static Future<
      ({
        bool success,
        String message,
        bool hasConflict,
        MyLifeOSCloudBackupMeta? serverBackup,
      })> uploadMyLifeOSBackup({
    required Uint8List zipBytes,
    required int schemaVersion,
    required bool includesPhotos,
    bool force = false,
  }) async {
    final session = await getSession();
    if (session.token == null || session.token!.isEmpty) {
      return (
        success: false,
        message: 'Inicia sesión con tu cuenta del ecosistema primero.',
        hasConflict: false,
        serverBackup: null,
      );
    }
    final cooldown = await getCloudflareCooldownRemaining();
    if (cooldown != null) {
      return (
        success: false,
        message: formatCooldownMessage(cooldown),
        hasConflict: false,
        serverBackup: null,
      );
    }
    try {
      // Despertar Render antes de enviar el archivo ZIP
      final wake = await ensureServerAwake();
      if (!wake.ok) {
        return (
          success: false,
          message: wake.errorMessage ??
              'El servidor en la nube no está disponible en este momento.',
          hasConflict: false,
          serverBackup: null,
        );
      }

      final baseUrl = await getBaseUrl();
      final identity = await getOrCreateDeviceIdentity();
      final checksum = sha256.convert(zipBytes).toString();
      final uploadUri = Uri.parse('$baseUrl/mylifeos/backup/upload');

      // Envío binario directo (application/zip) para ahorrar ~25% de ancho de banda y RAM
      var response = await _sendWithRetry(
        () => http
            .post(
              uploadUri,
              headers: {
                'Content-Type': 'application/zip',
                'Authorization': 'Bearer ${session.token}',
                'X-Device-Id': identity.deviceId,
                'X-Device-Name': Uri.encodeComponent(identity.deviceName),
                'X-Schema-Version': '$schemaVersion',
                'X-Includes-Photos': includesPhotos ? 'true' : 'false',
                'X-Checksum': checksum,
                if (session.serverUpdatedAt != null &&
                    session.serverUpdatedAt!.isNotEmpty)
                  'X-Base-Updated-At': session.serverUpdatedAt!,
                'X-Force': force ? 'true' : 'false',
              },
              body: zipBytes,
            )
            .timeout(const Duration(seconds: 180)),
      );

      // Compatibilidad retroactiva si el backend aún no ha sido actualizado para application/zip
      if ((response.statusCode == 400 || response.statusCode == 415) &&
          !_isCloudflareChallenge(response)) {
        response = await _sendWithRetry(
          () => http
              .post(
                uploadUri,
                headers: {
                  'Content-Type': 'application/json',
                  'Authorization': 'Bearer ${session.token}',
                },
                body: jsonEncode({
                  'deviceId': identity.deviceId,
                  'deviceName': identity.deviceName,
                  'schemaVersion': schemaVersion,
                  'includesPhotos': includesPhotos,
                  'checksum': checksum,
                  'payloadBase64': base64Encode(zipBytes),
                  'baseUpdatedAt': session.serverUpdatedAt,
                  'force': force,
                }),
              )
              .timeout(const Duration(seconds: 180)),
        );
      }

      final body = _tryDecodeMap(response.bodyBytes);
      if (response.statusCode == 401) {
        await signOut();
        return (
          success: false,
          message: 'Tu sesión expiró. Inicia sesión nuevamente.',
          hasConflict: false,
          serverBackup: null,
        );
      }
      if (response.statusCode == 409 &&
          body?['error'] == 'CONFLICT_NEWER_BACKUP') {
        return (
          success: false,
          hasConflict: true,
          serverBackup: MyLifeOSCloudBackupMeta.fromJson(
            body?['latestBackup'] as Map<String, dynamic>?,
          ),
          message: (body?['message'] ??
                  'Otro dispositivo guardó un respaldo más reciente.')
              .toString(),
        );
      }
      if (response.statusCode == 200) {
        final latest = MyLifeOSCloudBackupMeta.fromJson(
          body?['latestBackup'] as Map<String, dynamic>?,
        );
        final prefs = await SharedPreferences.getInstance();
        if (latest.updatedAt != null) {
          await prefs.setString(_serverUpdatedAtPrefKey, latest.updatedAt!);
        }
        if (latest.checksum != null && latest.checksum!.isNotEmpty) {
          await prefs.setString(_lastCloudChecksumPrefKey, latest.checksum!);
        }
        await prefs.setString(
          _lastCloudSyncedPrefKey,
          DateTime.now().toIso8601String(),
        );
        final unchanged = body?['unchanged'] == true;
        return (
          success: true,
          hasConflict: false,
          serverBackup: latest,
          message: unchanged
              ? '☁️ Tu respaldo en la nube ya está al día.'
              : '☁️ Backup de MyLifeOS subido a tu cuenta correctamente.',
        );
      }
      return (
        success: false,
        hasConflict: false,
        serverBackup: null,
        message: _friendlyErrorMessage(
          response.statusCode,
          body,
          response: response,
        ),
      );
    } catch (e) {
      return (
        success: false,
        hasConflict: false,
        serverBackup: null,
        message: 'Error subiendo respaldo de MyLifeOS: $e',
      );
    }
  }

  static Future<
      ({
        bool success,
        String message,
        Uint8List? zipBytes,
        MyLifeOSCloudBackupMeta? latestBackup,
      })> downloadMyLifeOSBackup() async {
    final session = await getSession();
    if (session.token == null || session.token!.isEmpty) {
      return (
        success: false,
        message: 'Inicia sesión primero.',
        zipBytes: null,
        latestBackup: null,
      );
    }
    final cooldown = await getCloudflareCooldownRemaining();
    if (cooldown != null) {
      return (
        success: false,
        message: formatCooldownMessage(cooldown),
        zipBytes: null,
        latestBackup: null,
      );
    }
    try {
      final wake = await ensureServerAwake();
      if (!wake.ok) {
        return (
          success: false,
          message: wake.errorMessage ??
              'El servidor en la nube no está disponible en este momento.',
          zipBytes: null,
          latestBackup: null,
        );
      }

      final baseUrl = await getBaseUrl();
      final response = await _sendWithRetry(
        () => http
            .get(
              Uri.parse('$baseUrl/mylifeos/backup/download'),
              headers: {'Authorization': 'Bearer ${session.token}'},
            )
            .timeout(const Duration(seconds: 180)),
      );

      final body = _tryDecodeMap(response.bodyBytes);
      if (response.statusCode == 401) {
        await signOut();
        return (
          success: false,
          message: 'Tu sesión expiró.',
          zipBytes: null,
          latestBackup: null,
        );
      }
      if (response.statusCode != 200 || body == null) {
        return (
          success: false,
          message: _friendlyErrorMessage(
            response.statusCode,
            body,
            response: response,
          ),
          zipBytes: null,
          latestBackup: null,
        );
      }

      final latest = MyLifeOSCloudBackupMeta.fromJson(
        body['latestBackup'] as Map<String, dynamic>?,
      );
      final rawB64 = body['payloadBase64'] as String?;
      if (rawB64 == null || rawB64.isEmpty) {
        return (
          success: false,
          message: 'El respaldo descargado está vacío.',
          zipBytes: null,
          latestBackup: latest,
        );
      }
      final bytes = Uint8List.fromList(base64Decode(rawB64));
      final actualChecksum = sha256.convert(bytes).toString();
      if (latest.checksum != null &&
          latest.checksum!.isNotEmpty &&
          actualChecksum != latest.checksum) {
        return (
          success: false,
          message:
              'Error de integridad: el archivo descargado no coincide con SHA-256.',
          zipBytes: null,
          latestBackup: latest,
        );
      }
      final prefs = await SharedPreferences.getInstance();
      if (latest.updatedAt != null) {
        await prefs.setString(_serverUpdatedAtPrefKey, latest.updatedAt!);
      }
      if (latest.checksum != null && latest.checksum!.isNotEmpty) {
        await prefs.setString(_lastCloudChecksumPrefKey, latest.checksum!);
      }
      await prefs.setString(
        _lastCloudSyncedPrefKey,
        DateTime.now().toIso8601String(),
      );
      return (
        success: true,
        message: 'Respaldo descargado',
        zipBytes: bytes,
        latestBackup: latest,
      );
    } catch (e) {
      return (
        success: false,
        message: 'Error descargando respaldo: $e',
        zipBytes: null,
        latestBackup: null,
      );
    }
  }

  // ── ECOSISTEMA WALLETAI ─────────────────────────────────────────────────────

  /// Descarga el resumen enriquecido publicado por WalletAI desde la nube.
  static Future<Map<String, dynamic>?> fetchSummaryJson() async {
    final session = await getSession();
    if (session.token == null || session.token!.isEmpty) return null;

    try {
      final baseUrl = await getBaseUrl();
      final response = await http
          .get(
            Uri.parse('$baseUrl/ecosystem/summary'),
            headers: {'Authorization': 'Bearer ${session.token}'},
          )
          .timeout(const Duration(seconds: 25));

      if (response.statusCode == 401) {
        await signOut();
        return null;
      }

      if (response.statusCode == 200) {
        final decoded = _tryDecodeMap(response.bodyBytes);
        final summary = decoded?['summary'];
        if (summary is Map<String, dynamic>) {
          return summary;
        }
      }
      return null;
    } catch (e) {
      debugPrint('[WalletCloudService] fetchSummaryJson error: $e');
      return null;
    }
  }

  /// Envía un gasto/ingreso pendiente desde MyLifeOS para que WalletAI lo importe.
  static Future<({bool success, String message})> sendPendingTransaction({
    required double amount,
    required String description,
    String type = 'expense',
    String categoryHint = 'Alimentación',
    String currency = 'PEN',
    List<Map<String, dynamic>> items = const [],
  }) async {
    final session = await getSession();
    if (session.token == null || session.token!.isEmpty) {
      return (
        success: false,
        message: 'Inicia sesión con tu Cuenta del Ecosistema primero.',
      );
    }

    try {
      final baseUrl = await getBaseUrl();
      final response = await http
          .post(
            Uri.parse('$baseUrl/ecosystem/pending-transactions'),
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer ${session.token}',
            },
            body: jsonEncode({
              'amount': amount,
              'type': type,
              'currency': currency,
              'description': description,
              'categoryHint': categoryHint,
              'source': 'mylifeos',
              'date': DateTime.now().toIso8601String(),
              'items': items,
            }),
          )
          .timeout(const Duration(seconds: 25));

      if (response.statusCode == 401) {
        await signOut();
        return (
          success: false,
          message: 'Tu sesión expiró. Vuelve a iniciar sesión en Ajustes.',
        );
      }

      if (response.statusCode >= 200 && response.statusCode < 300) {
        return (
          success: true,
          message: 'Enviado a WalletAI. Se importará al abrir la app.',
        );
      }

      final body = _tryDecodeMap(response.bodyBytes);
      return (
        success: false,
        message: _friendlyErrorMessage(response.statusCode, body),
      );
    } catch (e) {
      return (
        success: false,
        message: 'Error enviando movimiento a WalletAI: $e',
      );
    }
  }

  /// Proxy de IA autenticado vía Render (`/api/ai/generate`) con control de cuotas.
  static Future<String?> generateAI({
    String? systemPrompt,
    required String userMessage,
    bool expectJson = false,
    String? mediaBase64,
    String? mediaMimeType,
    List<Map<String, String>>? mediaItems,
    List<Map<String, String>>? history,
  }) async {
    _lastAiErrorMessage = null;
    final session = await getSession();
    if (session.token == null || session.token!.isEmpty) {
      _lastAiErrorMessage =
          'Inicia sesión en tu Cuenta del Ecosistema (Ajustes) para usar la IA.';
      debugPrint('[WalletCloudService] generateAI omitido: sin sesión activa.');
      return null;
    }

    final cooldown = await getCloudflareCooldownRemaining();
    if (cooldown != null) {
      _lastAiErrorMessage = formatCooldownMessage(cooldown);
      return null;
    }

    final remoteCfg = await fetchRemoteConfig();
    if (!remoteCfg.aiEnabled) {
      _lastAiErrorMessage =
          'La IA está temporalmente desactivada por mantenimiento.';
      return null;
    }

    try {
      final baseUrl = await getBaseUrl();
      final response = await http
          .post(
            Uri.parse('$baseUrl/ai/generate'),
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer ${session.token}',
            },
            body: jsonEncode({
              if (systemPrompt != null) 'systemPrompt': systemPrompt,
              'userMessage': userMessage,
              'expectJson': expectJson,
              if (mediaBase64 != null) 'mediaBase64': mediaBase64,
              if (mediaMimeType != null) 'mediaMimeType': mediaMimeType,
              if (mediaItems != null && mediaItems.isNotEmpty)
                'mediaItems': mediaItems,
              if (history != null && history.isNotEmpty) 'history': history,
            }),
          )
          .timeout(const Duration(seconds: 60));

      if (response.statusCode == 401) {
        await signOut();
        _lastAiErrorMessage =
            'Tu sesión expiró. Inicia sesión nuevamente en Ajustes para usar la IA.';
        return null;
      }

      if (_isCloudflareChallenge(response)) {
        await _recordCloudflareCooldown(response);
        _lastAiErrorMessage = _cfChallengeMessage;
        return null;
      }

      final decoded = _tryDecodeMap(response.bodyBytes);
      if (response.statusCode >= 200 && response.statusCode < 300) {
        if (decoded == null) return null;
        final directText = decoded['text'] as String?;
        if (directText != null && directText.isNotEmpty) return directText;

        final choices = decoded['choices'] as List<dynamic>?;
        if (choices != null && choices.isNotEmpty) {
          final first = choices.first as Map<String, dynamic>?;
          final msg = first?['message'] as Map<String, dynamic>?;
          final content = msg?['content'] as String?;
          if (content != null && content.isNotEmpty) return content;
        }
      } else {
        _lastAiErrorMessage = _friendlyErrorMessage(
          response.statusCode,
          decoded,
          response: response,
        );
      }
      return null;
    } catch (e) {
      _lastAiErrorMessage = 'No se pudo conectar con la IA en la nube.';
      debugPrint('[WalletCloudService] generateAI error: $e');
      return null;
    }
  }

  static Map<String, dynamic>? _tryDecodeMap(List<int> bodyBytes) {
    if (bodyBytes.isEmpty) return null;
    try {
      final decoded = jsonDecode(utf8.decode(bodyBytes));
      return decoded is Map<String, dynamic> ? decoded : null;
    } catch (_) {
      return null;
    }
  }

  static String _friendlyErrorMessage(
    int statusCode,
    Map<String, dynamic>? body, {
    http.Response? response,
  }) {
    if (response != null && _isCloudflareChallenge(response)) {
      return _cfChallengeMessage;
    }
    final serverMessage = body?['error'] ?? body?['message'];
    if (serverMessage != null && serverMessage.toString().trim().isNotEmpty) {
      return serverMessage.toString();
    }
    if (statusCode == 429) {
      return _cfChallengeMessage;
    }
    if (statusCode == 502 || statusCode == 503 || statusCode == 504) {
      return 'El servidor en la nube está despertando ($statusCode). Inténtalo nuevamente en unos segundos.';
    }
    return 'Error HTTP $statusCode';
  }
}
