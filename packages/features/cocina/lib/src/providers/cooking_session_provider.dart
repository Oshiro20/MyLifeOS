import 'dart:async';
import 'dart:convert';
import 'package:core/core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

const String _activeCookingSessionPrefsKey = 'cocina_active_cooking_session_v1';

/// Ingrediente extra añadido durante una sesión de cocina en curso.
class CookedExtraItem {
  final String pantryId;
  final String name;
  final double quantity;
  final String unit;

  const CookedExtraItem({
    required this.pantryId,
    required this.name,
    required this.quantity,
    required this.unit,
  });

  CookedExtraItem copyWith({double? quantity}) => CookedExtraItem(
        pantryId: pantryId,
        name: name,
        quantity: quantity ?? this.quantity,
        unit: unit,
      );

  Map<String, dynamic> toJson() => {
        'pantryId': pantryId,
        'name': name,
        'quantity': quantity,
        'unit': unit,
      };

  factory CookedExtraItem.fromJson(Map<String, dynamic> json) =>
      CookedExtraItem(
        pantryId: json['pantryId']?.toString() ?? '',
        name: json['name']?.toString() ?? '',
        quantity: (json['quantity'] as num?)?.toDouble() ?? 0.0,
        unit: json['unit']?.toString() ?? 'unidades',
      );
}

/// Represents an active cooking session
class CookingSession {
  final String id;
  final String recipeName;
  final String? recipeId;
  final DateTime startedAt;
  final int originalServings;
  final int scaledServings;
  final int? estimatedDurationMinutes; // Tiempo estimado de la receta
  final List<CookedExtraItem> extras;

  const CookingSession({
    required this.id,
    required this.recipeName,
    this.recipeId,
    required this.startedAt,
    required this.originalServings,
    this.scaledServings = 1,
    this.estimatedDurationMinutes,
    this.extras = const [],
  });

  /// Check if session has exceeded estimated time + 30min buffer
  bool get isExpired {
    if (estimatedDurationMinutes == null) return false;
    final elapsed = DateTime.now().difference(startedAt);
    final limit = Duration(minutes: estimatedDurationMinutes! + 30);
    return elapsed > limit;
  }

  /// Check if session is older than 2 hours (safety limit)
  bool get isTooOld {
    final elapsed = DateTime.now().difference(startedAt);
    return elapsed > const Duration(hours: 2);
  }

  CookingSession copyWith({
    String? id,
    String? recipeName,
    String? recipeId,
    DateTime? startedAt,
    int? originalServings,
    int? scaledServings,
    int? estimatedDurationMinutes,
    List<CookedExtraItem>? extras,
  }) =>
      CookingSession(
        id: id ?? this.id,
        recipeName: recipeName ?? this.recipeName,
        recipeId: recipeId ?? this.recipeId,
        startedAt: startedAt ?? this.startedAt,
        originalServings: originalServings ?? this.originalServings,
        scaledServings: scaledServings ?? this.scaledServings,
        estimatedDurationMinutes:
            estimatedDurationMinutes ?? this.estimatedDurationMinutes,
        extras: extras ?? this.extras,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'recipeName': recipeName,
        if (recipeId != null) 'recipeId': recipeId,
        'startedAt': startedAt.toIso8601String(),
        'originalServings': originalServings,
        'scaledServings': scaledServings,
        if (estimatedDurationMinutes != null)
          'estimatedDurationMinutes': estimatedDurationMinutes,
        'extras': extras.map((e) => e.toJson()).toList(),
      };

  factory CookingSession.fromJson(Map<String, dynamic> json) => CookingSession(
        id: json['id']?.toString() ??
            DateTime.now().millisecondsSinceEpoch.toString(),
        recipeName: json['recipeName']?.toString() ?? 'Receta en curso',
        recipeId: json['recipeId']?.toString(),
        startedAt: DateTime.tryParse(json['startedAt']?.toString() ?? '') ??
            DateTime.now(),
        originalServings: (json['originalServings'] as num?)?.toInt() ?? 1,
        scaledServings: (json['scaledServings'] as num?)?.toInt() ?? 1,
        estimatedDurationMinutes:
            (json['estimatedDurationMinutes'] as num?)?.toInt(),
        extras: (json['extras'] as List?)
                ?.whereType<Map>()
                .map((e) =>
                    CookedExtraItem.fromJson(Map<String, dynamic>.from(e)))
                .toList() ??
            const [],
      );
}

class CookingSessionNotifier extends Notifier<CookingSession?> {
  Timer? _autoEndTimer;
  bool _restored = false;
  Future<void> _persistChain = Future.value();

  @override
  CookingSession? build() {
    ref.onDispose(() {
      _autoEndTimer?.cancel();
    });
    if (!_restored) {
      _restored = true;
      Future.microtask(_restorePersistedSession);
    }
    return null;
  }

  Future<void> _restorePersistedSession() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_activeCookingSessionPrefsKey);
      if (raw == null || raw.isEmpty) return;
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return;
      final session =
          CookingSession.fromJson(Map<String, dynamic>.from(decoded));
      if (session.isTooOld) {
        await prefs.remove(_activeCookingSessionPrefsKey);
        return;
      }
      if (state == null) {
        state = session;
        _armAutoEndTimer(session);
      }
    } catch (_) {}
  }

  Future<void> _persist(CookingSession? session) {
    _persistChain = _persistChain.then((_) async {
      try {
        final prefs = await SharedPreferences.getInstance();
        if (session == null) {
          await prefs.remove(_activeCookingSessionPrefsKey);
        } else {
          await prefs.setString(
            _activeCookingSessionPrefsKey,
            jsonEncode(session.toJson()),
          );
        }
      } catch (_) {}
    });
    return _persistChain;
  }

  void _armAutoEndTimer(CookingSession session) {
    _autoEndTimer?.cancel();
    final autoEndMinutes = session.estimatedDurationMinutes != null
        ? (session.estimatedDurationMinutes! + 30).clamp(30, 120)
        : 120;
    final endsAt = session.startedAt.add(Duration(minutes: autoEndMinutes));
    final remaining = endsAt.difference(DateTime.now());
    if (remaining <= Duration.zero) {
      endSession();
      return;
    }
    _autoEndTimer = Timer(remaining, endSession);
  }

  void startSession({
    required String recipeName,
    String? recipeId,
    required int originalServings,
    int scaledServings = 1,
    int? estimatedDurationMinutes,
  }) {
    _autoEndTimer?.cancel();

    final next = CookingSession(
      id: DateTime.now().millisecondsSinceEpoch.toString(),
      recipeName: recipeName,
      recipeId: recipeId,
      startedAt: DateTime.now(),
      originalServings: originalServings,
      scaledServings: scaledServings,
      estimatedDurationMinutes: estimatedDurationMinutes,
    );
    state = next;
    _armAutoEndTimer(next);
    unawaited(_persist(next));

    if (estimatedDurationMinutes != null &&
        estimatedDurationMinutes > 0 &&
        ref.read(notificationSettingsProvider).cookingTimerEnabled) {
      unawaited(
        ref.read(appNotificationsServiceProvider).scheduleCookingTimer(
              recipeName: recipeName,
              minutes: estimatedDurationMinutes,
            ),
      );
    }
  }

  /// Extiende el tiempo estimado de la sesión activa (ej. botón "+5 min").
  void extendTimerMinutes(int extraMinutes) {
    final current = state;
    if (current == null || extraMinutes <= 0) return;
    final elapsed = DateTime.now().difference(current.startedAt).inMinutes;
    final base = current.estimatedDurationMinutes ?? elapsed;
    final nextDuration = (base > elapsed ? base : elapsed) + extraMinutes;
    final updated = current.copyWith(estimatedDurationMinutes: nextDuration);
    state = updated;
    _armAutoEndTimer(updated);
    unawaited(_persist(updated));

    if (ref.read(notificationSettingsProvider).cookingTimerEnabled) {
      final remaining = (nextDuration - elapsed).clamp(1, 240);
      unawaited(
        ref.read(appNotificationsServiceProvider).scheduleCookingTimer(
              recipeName: updated.recipeName,
              minutes: remaining,
            ),
      );
    }
  }

  void updateScaledServings(int servings) {
    if (state != null) {
      final updated = state!.copyWith(scaledServings: servings);
      state = updated;
      unawaited(_persist(updated));
    }
  }

  void addExtra({
    required String pantryId,
    required String name,
    required double quantity,
    required String unit,
  }) {
    final current = state;
    if (current == null || quantity <= 0) return;
    final list = List<CookedExtraItem>.from(current.extras);
    final idx = list.indexWhere(
        (e) => e.name.toLowerCase() == name.toLowerCase() && e.unit == unit);
    if (idx != -1) {
      list[idx] = list[idx].copyWith(quantity: list[idx].quantity + quantity);
    } else {
      list.add(CookedExtraItem(
        pantryId: pantryId,
        name: name,
        quantity: quantity,
        unit: unit,
      ));
    }
    final updated = current.copyWith(extras: list);
    state = updated;
    unawaited(_persist(updated));
  }

  void endSession() {
    _autoEndTimer?.cancel();
    _autoEndTimer = null;
    state = null;
    unawaited(_persist(null));
    unawaited(ref.read(appNotificationsServiceProvider).cancelCookingTimer());
  }

  bool get isActive => state != null;
}

final cookingSessionProvider =
    NotifierProvider<CookingSessionNotifier, CookingSession?>(
        CookingSessionNotifier.new);
