import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest_all.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

const _notifSettingsPrefsKey = 'mylifeos_notification_settings_v1';

/// IDs estandarizados de botones de acción rápida en notificaciones Android.
class NotificationActionIds {
  static const String cookNow = 'cook_now';
  static const String servePrepared = 'serve_prepared';
  static const String snooze30m = 'snooze_30m';
  static const String timerPlus5m = 'timer_plus_5m';
  static const String timerFinish = 'timer_finish';
  static const String rescueRecipes = 'rescue_recipes';
  static const String snooze4h = 'snooze_4h';
  static const String laundryDone = 'laundry_done';
  static const String snooze24h = 'snooze_24h';
  static const String openFoodCoach = 'open_foodcoach';
  static const String openShopping = 'open_shopping';
  static const String openWeeklyPlan = 'open_weekly_plan';
  static const String openArmario = 'open_armario';
}

class DailyNotificationTime {
  final int hour;
  final int minute;

  const DailyNotificationTime(this.hour, this.minute);

  int get totalMinutes => hour * 60 + minute;

  String format24h() =>
      '${hour.toString().padLeft(2, '0')}:${minute.toString().padLeft(2, '0')}';

  Map<String, dynamic> toJson() => {'hour': hour, 'minute': minute};

  factory DailyNotificationTime.fromJson(
    Map<String, dynamic>? json, {
    required DailyNotificationTime fallback,
  }) {
    if (json == null) return fallback;
    final h = (json['hour'] as num?)?.toInt();
    final m = (json['minute'] as num?)?.toInt();
    if (h == null || m == null || h < 0 || h > 23 || m < 0 || m > 59) {
      return fallback;
    }
    return DailyNotificationTime(h, m);
  }

  @override
  bool operator ==(Object other) =>
      other is DailyNotificationTime &&
      other.hour == hour &&
      other.minute == minute;

  @override
  int get hashCode => Object.hash(hour, minute);
}

class NotificationSettings {
  final bool mealsEnabled;
  final DailyNotificationTime breakfastTime;
  final DailyNotificationTime lunchTime;
  final DailyNotificationTime dinnerTime;
  final bool expiryAlertsEnabled;
  final DailyNotificationTime expiryAlertTime;
  final bool cookingTimerEnabled;
  final bool laundryReminderEnabled;
  final DailyNotificationTime laundryTime;
  final List<int> laundryWeekdays; // 1=Lun .. 7=Dom
  final bool prepNightEnabled;
  final DailyNotificationTime prepNightTime;
  final bool foodCoachEveningEnabled;
  final DailyNotificationTime foodCoachTime;
  final bool outfitMorningEnabled;
  final DailyNotificationTime outfitTime;
  final bool weeklyPlanReminderEnabled;
  final int weeklyPlanWeekday; // 1=Lun .. 7=Dom
  final DailyNotificationTime weeklyPlanTime;
  final bool quietHoursEnabled;
  final DailyNotificationTime quietStart;
  final DailyNotificationTime quietEnd;

  const NotificationSettings({
    this.mealsEnabled = true,
    this.breakfastTime = const DailyNotificationTime(7, 30),
    this.lunchTime = const DailyNotificationTime(11, 30),
    this.dinnerTime = const DailyNotificationTime(18, 30),
    this.expiryAlertsEnabled = true,
    this.expiryAlertTime = const DailyNotificationTime(9, 30),
    this.cookingTimerEnabled = true,
    this.laundryReminderEnabled = true,
    this.laundryTime = const DailyNotificationTime(19, 30),
    this.laundryWeekdays = const [1, 2, 3, 4, 5, 6, 7],
    this.prepNightEnabled = true,
    this.prepNightTime = const DailyNotificationTime(20, 30),
    this.foodCoachEveningEnabled = true,
    this.foodCoachTime = const DailyNotificationTime(20, 0),
    this.outfitMorningEnabled = true,
    this.outfitTime = const DailyNotificationTime(7, 15),
    this.weeklyPlanReminderEnabled = true,
    this.weeklyPlanWeekday = DateTime.sunday,
    this.weeklyPlanTime = const DailyNotificationTime(17, 0),
    this.quietHoursEnabled = false,
    this.quietStart = const DailyNotificationTime(22, 30),
    this.quietEnd = const DailyNotificationTime(7, 0),
  });

  /// Retorna `true` si [time] cae dentro de la franja silenciosa activa.
  bool isInQuietHours(DailyNotificationTime time) {
    if (!quietHoursEnabled) return false;
    final t = time.totalMinutes;
    final start = quietStart.totalMinutes;
    final end = quietEnd.totalMinutes;
    if (start == end) return false;
    if (start < end) {
      return t >= start && t < end;
    }
    // Franja cruza medianoche (ej. 22:30 -> 07:00)
    return t >= start || t < end;
  }

  /// Si [time] cae en horas silenciosas, la desplaza al fin de la franja silenciosa.
  DailyNotificationTime adjustForQuietHours(DailyNotificationTime time) =>
      isInQuietHours(time) ? quietEnd : time;

  NotificationSettings copyWith({
    bool? mealsEnabled,
    DailyNotificationTime? breakfastTime,
    DailyNotificationTime? lunchTime,
    DailyNotificationTime? dinnerTime,
    bool? expiryAlertsEnabled,
    DailyNotificationTime? expiryAlertTime,
    bool? cookingTimerEnabled,
    bool? laundryReminderEnabled,
    DailyNotificationTime? laundryTime,
    List<int>? laundryWeekdays,
    bool? prepNightEnabled,
    DailyNotificationTime? prepNightTime,
    bool? foodCoachEveningEnabled,
    DailyNotificationTime? foodCoachTime,
    bool? outfitMorningEnabled,
    DailyNotificationTime? outfitTime,
    bool? weeklyPlanReminderEnabled,
    int? weeklyPlanWeekday,
    DailyNotificationTime? weeklyPlanTime,
    bool? quietHoursEnabled,
    DailyNotificationTime? quietStart,
    DailyNotificationTime? quietEnd,
  }) =>
      NotificationSettings(
        mealsEnabled: mealsEnabled ?? this.mealsEnabled,
        breakfastTime: breakfastTime ?? this.breakfastTime,
        lunchTime: lunchTime ?? this.lunchTime,
        dinnerTime: dinnerTime ?? this.dinnerTime,
        expiryAlertsEnabled: expiryAlertsEnabled ?? this.expiryAlertsEnabled,
        expiryAlertTime: expiryAlertTime ?? this.expiryAlertTime,
        cookingTimerEnabled: cookingTimerEnabled ?? this.cookingTimerEnabled,
        laundryReminderEnabled:
            laundryReminderEnabled ?? this.laundryReminderEnabled,
        laundryTime: laundryTime ?? this.laundryTime,
        laundryWeekdays: laundryWeekdays ?? this.laundryWeekdays,
        prepNightEnabled: prepNightEnabled ?? this.prepNightEnabled,
        prepNightTime: prepNightTime ?? this.prepNightTime,
        foodCoachEveningEnabled:
            foodCoachEveningEnabled ?? this.foodCoachEveningEnabled,
        foodCoachTime: foodCoachTime ?? this.foodCoachTime,
        outfitMorningEnabled: outfitMorningEnabled ?? this.outfitMorningEnabled,
        outfitTime: outfitTime ?? this.outfitTime,
        weeklyPlanReminderEnabled:
            weeklyPlanReminderEnabled ?? this.weeklyPlanReminderEnabled,
        weeklyPlanWeekday: weeklyPlanWeekday ?? this.weeklyPlanWeekday,
        weeklyPlanTime: weeklyPlanTime ?? this.weeklyPlanTime,
        quietHoursEnabled: quietHoursEnabled ?? this.quietHoursEnabled,
        quietStart: quietStart ?? this.quietStart,
        quietEnd: quietEnd ?? this.quietEnd,
      );

  Map<String, dynamic> toJson() => {
        'mealsEnabled': mealsEnabled,
        'breakfastTime': breakfastTime.toJson(),
        'lunchTime': lunchTime.toJson(),
        'dinnerTime': dinnerTime.toJson(),
        'expiryAlertsEnabled': expiryAlertsEnabled,
        'expiryAlertTime': expiryAlertTime.toJson(),
        'cookingTimerEnabled': cookingTimerEnabled,
        'laundryReminderEnabled': laundryReminderEnabled,
        'laundryTime': laundryTime.toJson(),
        'laundryWeekdays': laundryWeekdays,
        'prepNightEnabled': prepNightEnabled,
        'prepNightTime': prepNightTime.toJson(),
        'foodCoachEveningEnabled': foodCoachEveningEnabled,
        'foodCoachTime': foodCoachTime.toJson(),
        'outfitMorningEnabled': outfitMorningEnabled,
        'outfitTime': outfitTime.toJson(),
        'weeklyPlanReminderEnabled': weeklyPlanReminderEnabled,
        'weeklyPlanWeekday': weeklyPlanWeekday,
        'weeklyPlanTime': weeklyPlanTime.toJson(),
        'quietHoursEnabled': quietHoursEnabled,
        'quietStart': quietStart.toJson(),
        'quietEnd': quietEnd.toJson(),
      };

  factory NotificationSettings.fromJson(Map<String, dynamic> json) {
    final rawDays = json['laundryWeekdays'];
    final parsedDays = rawDays is List
        ? rawDays
            .map((e) => (e as num?)?.toInt())
            .whereType<int>()
            .where((d) => d >= 1 && d <= 7)
            .toSet()
            .toList()
        : const [1, 2, 3, 4, 5, 6, 7];
    final wkDay = ((json['weeklyPlanWeekday'] as num?)?.toInt() ?? DateTime.sunday)
        .clamp(1, 7);

    return NotificationSettings(
      mealsEnabled: json['mealsEnabled'] as bool? ?? true,
      breakfastTime: DailyNotificationTime.fromJson(
        json['breakfastTime'] as Map<String, dynamic>?,
        fallback: const DailyNotificationTime(7, 30),
      ),
      lunchTime: DailyNotificationTime.fromJson(
        json['lunchTime'] as Map<String, dynamic>?,
        fallback: const DailyNotificationTime(11, 30),
      ),
      dinnerTime: DailyNotificationTime.fromJson(
        json['dinnerTime'] as Map<String, dynamic>?,
        fallback: const DailyNotificationTime(18, 30),
      ),
      expiryAlertsEnabled: json['expiryAlertsEnabled'] as bool? ?? true,
      expiryAlertTime: DailyNotificationTime.fromJson(
        json['expiryAlertTime'] as Map<String, dynamic>?,
        fallback: const DailyNotificationTime(9, 30),
      ),
      cookingTimerEnabled: json['cookingTimerEnabled'] as bool? ?? true,
      laundryReminderEnabled: json['laundryReminderEnabled'] as bool? ?? true,
      laundryTime: DailyNotificationTime.fromJson(
        json['laundryTime'] as Map<String, dynamic>?,
        fallback: const DailyNotificationTime(19, 30),
      ),
      laundryWeekdays:
          parsedDays.isEmpty ? const [1, 2, 3, 4, 5, 6, 7] : (parsedDays..sort()),
      prepNightEnabled: json['prepNightEnabled'] as bool? ?? true,
      prepNightTime: DailyNotificationTime.fromJson(
        json['prepNightTime'] as Map<String, dynamic>?,
        fallback: const DailyNotificationTime(20, 30),
      ),
      foodCoachEveningEnabled: json['foodCoachEveningEnabled'] as bool? ?? true,
      foodCoachTime: DailyNotificationTime.fromJson(
        json['foodCoachTime'] as Map<String, dynamic>?,
        fallback: const DailyNotificationTime(20, 0),
      ),
      outfitMorningEnabled: json['outfitMorningEnabled'] as bool? ?? true,
      outfitTime: DailyNotificationTime.fromJson(
        json['outfitTime'] as Map<String, dynamic>?,
        fallback: const DailyNotificationTime(7, 15),
      ),
      weeklyPlanReminderEnabled:
          json['weeklyPlanReminderEnabled'] as bool? ?? true,
      weeklyPlanWeekday: wkDay,
      weeklyPlanTime: DailyNotificationTime.fromJson(
        json['weeklyPlanTime'] as Map<String, dynamic>?,
        fallback: const DailyNotificationTime(17, 0),
      ),
      quietHoursEnabled: json['quietHoursEnabled'] as bool? ?? false,
      quietStart: DailyNotificationTime.fromJson(
        json['quietStart'] as Map<String, dynamic>?,
        fallback: const DailyNotificationTime(22, 30),
      ),
      quietEnd: DailyNotificationTime.fromJson(
        json['quietEnd'] as Map<String, dynamic>?,
        fallback: const DailyNotificationTime(7, 0),
      ),
    );
  }
}

class SmartNotificationContext {
  final int expiringPantryCount;
  final List<String> expiringPantryNames;
  final int preparedMealsCount;
  final String? firstPreparedMealName;
  final int urgentPreparedMealsCount;
  final String? urgentPreparedMealName;
  final int dirtyGarmentsCount;
  final String? todayBreakfastName;
  final String? todayLunchName;
  final String? todayDinnerName;
  final List<String> tomorrowPrepHints;
  final int pendingOutsideMealsCount;
  final String? firstOutsideMealName;
  final int? remainingProteinGrams;
  final int? remainingCalories;
  final int pendingShoppingCount;
  final bool hasWeeklyPlanThisWeek;
  final String? morningWeatherHint;
  final String? ootdSummary;
  final int pendingPoultryCount;

  const SmartNotificationContext({
    this.expiringPantryCount = 0,
    this.expiringPantryNames = const [],
    this.preparedMealsCount = 0,
    this.firstPreparedMealName,
    this.urgentPreparedMealsCount = 0,
    this.urgentPreparedMealName,
    this.dirtyGarmentsCount = 0,
    this.todayBreakfastName,
    this.todayLunchName,
    this.todayDinnerName,
    this.tomorrowPrepHints = const [],
    this.pendingOutsideMealsCount = 0,
    this.firstOutsideMealName,
    this.remainingProteinGrams,
    this.remainingCalories,
    this.pendingShoppingCount = 0,
    this.hasWeeklyPlanThisWeek = true,
    this.morningWeatherHint,
    this.ootdSummary,
    this.pendingPoultryCount = 0,
  });
}

/// Motor centralizado de notificaciones locales programadas de MyLifeOS:
/// comidas diarias, caducidad, preparación nocturna, temporizador de cocción,
/// FoodCoach, Armario, Plan Semanal y acciones rápidas en segundo plano.
class AppNotificationsService {
  static const int breakfastId = 2001;
  static const int lunchId = 2002;
  static const int dinnerId = 2003;
  static const int expiryId = 2004;
  static const int laundryId = 2005;
  static const int prepNightId = 2006;
  static const int foodCoachEveningId = 2007;
  static const int outfitMorningId = 2008;
  static const int weeklyPlanId = 2009;
  static const int cookingTimerId = 2010;
  static const int urgentLeftoverId = 2011;
  static const int walletActionId = 2012;
  static const int backupAlertId = 2013;
  static const int testNotificationId = 2099;

  static AndroidNotificationDetails _mealsChannelDetails({
    bool hasPreparedMeal = false,
  }) =>
      AndroidNotificationDetails(
        'mylifeos_meals',
        'Recordatorios de comidas',
        channelDescription:
            'Sugerencias diarias para Desayuno, Almuerzo y Cena según tu despensa.',
        importance: Importance.high,
        priority: Priority.high,
        actions: [
          const AndroidNotificationAction(
            NotificationActionIds.cookNow,
            '🍳 Cocinar',
            showsUserInterface: true,
          ),
          if (hasPreparedMeal)
            const AndroidNotificationAction(
              NotificationActionIds.servePrepared,
              '🥡 Servir refri',
              showsUserInterface: false,
            ),
          const AndroidNotificationAction(
            NotificationActionIds.snooze30m,
            '⏰ +30 min',
            showsUserInterface: false,
          ),
        ],
      );

  static const _mealsChannelSimple = AndroidNotificationDetails(
    'mylifeos_meals',
    'Recordatorios de comidas',
    channelDescription:
        'Sugerencias diarias para Desayuno, Almuerzo y Cena según tu despensa.',
    importance: Importance.high,
    priority: Priority.high,
  );

  static AndroidNotificationDetails _pantryChannelDetails() =>
      const AndroidNotificationDetails(
        'mylifeos_pantry_alerts',
        'Alertas de despensa y refri',
        channelDescription:
            'Avisos de ingredientes por vencer y comidas listas en el refrigerador.',
        importance: Importance.high,
        priority: Priority.high,
        actions: [
          AndroidNotificationAction(
            NotificationActionIds.rescueRecipes,
            '✨ Recetas rescate',
            showsUserInterface: true,
          ),
          AndroidNotificationAction(
            NotificationActionIds.snooze4h,
            '⏰ +4 h',
            showsUserInterface: false,
          ),
        ],
      );

  static AndroidNotificationDetails _timerChannelDetails() =>
      const AndroidNotificationDetails(
        'mylifeos_cooking_timer',
        'Temporizador de cocina',
        channelDescription: 'Aviso cuando termina el tiempo de una receta activa.',
        importance: Importance.max,
        priority: Priority.max,
        actions: [
          AndroidNotificationAction(
            NotificationActionIds.timerFinish,
            '🍽️ Terminar / Sobras',
            showsUserInterface: true,
          ),
          AndroidNotificationAction(
            NotificationActionIds.timerPlus5m,
            '⏱ +5 min',
            showsUserInterface: false,
          ),
        ],
      );

  static AndroidNotificationDetails _wardrobeChannelDetails({
    bool forLaundry = true,
  }) =>
      AndroidNotificationDetails(
        'mylifeos_wardrobe',
        'Recordatorios de Armario',
        channelDescription: 'Avisos de outfit diario y prendas pendientes de lavado.',
        importance: Importance.defaultImportance,
        priority: Priority.defaultPriority,
        actions: forLaundry
            ? const [
                AndroidNotificationAction(
                  NotificationActionIds.laundryDone,
                  '🧺 Ya lavé todo',
                  showsUserInterface: false,
                ),
                AndroidNotificationAction(
                  NotificationActionIds.snooze24h,
                  '📅 Mañana',
                  showsUserInterface: false,
                ),
              ]
            : const [
                AndroidNotificationAction(
                  NotificationActionIds.openArmario,
                  '👕 Ver Outfit',
                  showsUserInterface: true,
                ),
              ],
      );

  static AndroidNotificationDetails _coachAndPlanChannelDetails({
    required List<AndroidNotificationAction> actions,
  }) =>
      AndroidNotificationDetails(
        'mylifeos_coach_plan',
        'Coach, Plan Semanal y Compras',
        channelDescription:
            'Avisos de preparación nocturna, FoodCoach, lista de compras y WalletAI.',
        importance: Importance.high,
        priority: Priority.high,
        actions: actions,
      );

  static bool _tzInitialized = false;

  final FlutterLocalNotificationsPlugin? _plugin;

  const AppNotificationsService([this._plugin]);

  /// Inicializa la base de zonas horarias y configura `tz.local` según el offset real.
  static void ensureTimeZonesInitialized() {
    if (_tzInitialized) return;
    tz_data.initializeTimeZones();
    final location = resolveLocationForOffset(DateTime.now().timeZoneOffset);
    tz.setLocalLocation(location);
    _tzInitialized = true;
  }

  /// Mapea el offset horario del dispositivo a una `tz.Location` válida sin plugin nativo.
  static tz.Location resolveLocationForOffset(Duration offset) {
    if (!_tzInitialized) {
      tz_data.initializeTimeZones();
      _tzInitialized = true;
    }
    final hours = offset.inHours;
    final preferred = switch (hours) {
      -5 => 'America/Lima',
      -6 => 'America/Mexico_City',
      -4 => 'America/La_Paz',
      -3 => 'America/Argentina/Buenos_Aires',
      -7 => 'America/Denver',
      -8 => 'America/Los_Angeles',
      0 => 'UTC',
      1 => 'Europe/Madrid',
      2 => 'Europe/Madrid',
      _ => null,
    };
    if (preferred != null) {
      try {
        return tz.getLocation(preferred);
      } catch (_) {}
    }
    // POSIX Etc/GMT usa signo invertido: UTC-5 -> Etc/GMT+5
    if (hours >= -12 && hours <= 14) {
      final posixSign = hours <= 0 ? '+${-hours}' : '-$hours';
      try {
        return tz.getLocation('Etc/GMT$posixSign');
      } catch (_) {}
    }
    return tz.UTC;
  }

  /// Solicita permiso POST_NOTIFICATIONS en Android 13+.
  Future<bool> requestPermissions() async {
    final plugin = _plugin;
    if (plugin == null) return false;
    try {
      final android = plugin.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();
      final granted = await android?.requestNotificationsPermission();
      return granted ?? true;
    } catch (e) {
      debugPrint('[AppNotificationsService] requestPermissions error: $e');
      return false;
    }
  }

  /// Verifica si el permiso de notificaciones está activo en el sistema.
  Future<bool> areNotificationsEnabled() async {
    final plugin = _plugin;
    if (plugin == null) return true;
    try {
      final android = plugin.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();
      return await android?.areNotificationsEnabled() ?? true;
    } catch (_) {
      return true;
    }
  }

  /// Verifica si Android permite programar alarmas exactas (Android 12+).
  Future<bool> canScheduleExactAlarms() async {
    final plugin = _plugin;
    if (plugin == null) return false;
    try {
      final android = plugin.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();
      return await android?.canScheduleExactNotifications() ?? true;
    } catch (_) {
      return false;
    }
  }

  static const MethodChannel _bgChannel = MethodChannel(
    'mylifeos/background_permissions',
  );

  /// Verifica si Android ignora optimizaciones de batería (segundo plano sin restricciones).
  Future<bool> isIgnoringBatteryOptimizations() async {
    try {
      final res = await _bgChannel.invokeMethod<bool>(
        'isIgnoringBatteryOptimizations',
      );
      return res ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Abre el diálogo oficial de Android para permitir ejecución en segundo plano sin restricciones.
  Future<bool> requestIgnoreBatteryOptimizations() async {
    try {
      final res = await _bgChannel.invokeMethod<bool>(
        'requestIgnoreBatteryOptimizations',
      );
      return res ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Abre los ajustes de la app en Android (útil para activar Inicio automático en Xiaomi/Honor/Oppo).
  Future<void> openAppSettings() async {
    try {
      await _bgChannel.invokeMethod('openAppSettings');
    } catch (_) {}
  }

  /// Solicita permiso de alarmas exactas en Android 12+.
  Future<bool> requestExactAlarmPermission() async {
    final plugin = _plugin;
    if (plugin == null) return false;
    try {
      final android = plugin.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();
      final granted = await android?.requestExactAlarmsPermission();
      return granted ?? await canScheduleExactAlarms();
    } catch (e) {
      debugPrint(
          '[AppNotificationsService] requestExactAlarmPermission error: $e');
      return false;
    }
  }

  /// Lee las preferencias persistidas de notificaciones sin depender de Riverpod
  /// (útil tanto en segundo plano con WorkManager como en arranque inicial).
  static Future<NotificationSettings> loadPersistedSettings() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_notifSettingsPrefsKey);
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is Map) {
          return NotificationSettings.fromJson(
            Map<String, dynamic>.from(decoded),
          );
        }
      }
    } catch (_) {}
    return const NotificationSettings();
  }

  Future<void> _zonedScheduleSafe({
    required int id,
    required String title,
    required String body,
    required tz.TZDateTime scheduledDate,
    required NotificationDetails details,
    DateTimeComponents? matchDateTimeComponents,
    String? payload,
  }) async {
    final plugin = _plugin;
    if (plugin == null) return;
    final canExact = await canScheduleExactAlarms();
    final primaryMode = canExact
        ? AndroidScheduleMode.exactAllowWhileIdle
        : AndroidScheduleMode.inexactAllowWhileIdle;
    try {
      await plugin.zonedSchedule(
        id,
        title,
        body,
        scheduledDate,
        details,
        androidScheduleMode: primaryMode,
        uiLocalNotificationDateInterpretation:
            UILocalNotificationDateInterpretation.absoluteTime,
        matchDateTimeComponents: matchDateTimeComponents,
        payload: payload,
      );
    } catch (e) {
      if (primaryMode == AndroidScheduleMode.exactAllowWhileIdle) {
        debugPrint(
          '[AppNotificationsService] exactAllowWhileIdle falló ($e), usando inexactAllowWhileIdle',
        );
        await plugin.zonedSchedule(
          id,
          title,
          body,
          scheduledDate,
          details,
          androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
          uiLocalNotificationDateInterpretation:
              UILocalNotificationDateInterpretation.absoluteTime,
          matchDateTimeComponents: matchDateTimeComponents,
          payload: payload,
        );
      } else {
        debugPrint('[AppNotificationsService] zonedSchedule error: $e');
      }
    }
  }

  /// Construye el texto contextual para Desayuno, Almuerzo o Cena.
  static ({String title, String body}) buildMealCopy({
    required int mealSlot, // 0=desayuno, 1=almuerzo, 2=cena
    required SmartNotificationContext ctx,
  }) {
    if (mealSlot == 0) {
      final body = ctx.todayBreakfastName != null
          ? 'Plan de hoy: ${ctx.todayBreakfastName}. Toca para ver ingredientes.'
          : 'Abre tu lista rápida de desayunos listos con tu despensa actual.';
      return (title: '🌅 Hora del desayuno', body: body);
    }
    if (mealSlot == 1) {
      final urgentHint = ctx.expiringPantryNames.isNotEmpty
          ? ' Aprovecha ${ctx.expiringPantryNames.take(2).join(' y ')} antes de que venzan.'
          : '';
      final body = ctx.todayLunchName != null
          ? 'Plan de hoy: ${ctx.todayLunchName}.$urgentHint'
          : 'Revisa tus sugerencias rápidas de almuerzo.$urgentHint';
      return (title: '🍛 ¿Qué almorzamos hoy?', body: body);
    }
    if (ctx.firstPreparedMealName != null && ctx.preparedMealsCount > 0) {
      return (
        title: '🌙 Tienes comida lista en refri',
        body:
            'Te queda ${ctx.firstPreparedMealName} listo para recalentar y servir hoy.',
      );
    }
    final body = ctx.todayDinnerName != null
        ? 'Plan de hoy: ${ctx.todayDinnerName}. Toca para comenzar.'
        : 'Mira tus opciones ligeras y rápidas para cenar hoy.';
    return (title: '🌙 Sugerencias para la cena', body: body);
  }

  static tz.TZDateTime nextInstanceOfTime(
    DailyNotificationTime time, {
    tz.TZDateTime? now,
  }) {
    ensureTimeZonesInitialized();
    final refNow = now ?? tz.TZDateTime.now(tz.local);
    var scheduled = tz.TZDateTime(
      tz.local,
      refNow.year,
      refNow.month,
      refNow.day,
      time.hour,
      time.minute,
    );
    if (!scheduled.isAfter(refNow)) {
      scheduled = scheduled.add(const Duration(days: 1));
    }
    return scheduled;
  }

  /// Calcula la próxima ocurrencia de una hora en cualquiera de los [weekdays] (1=Lun..7=Dom).
  static tz.TZDateTime nextInstanceOfWeekdays(
    List<int> weekdays,
    DailyNotificationTime time, {
    tz.TZDateTime? now,
  }) {
    ensureTimeZonesInitialized();
    final validDays =
        weekdays.where((d) => d >= 1 && d <= 7).toSet();
    if (validDays.isEmpty || validDays.length == 7) {
      return nextInstanceOfTime(time, now: now);
    }
    final refNow = now ?? tz.TZDateTime.now(tz.local);
    for (var offset = 0; offset <= 7; offset++) {
      final candidateDay = refNow.add(Duration(days: offset));
      if (!validDays.contains(candidateDay.weekday)) continue;
      final candidate = tz.TZDateTime(
        tz.local,
        candidateDay.year,
        candidateDay.month,
        candidateDay.day,
        time.hour,
        time.minute,
      );
      if (candidate.isAfter(refNow)) return candidate;
    }
    return nextInstanceOfTime(time, now: now);
  }

  /// Sincroniza todas las notificaciones programadas según preferencias y contexto real.
  Future<void> syncScheduledNotifications({
    required NotificationSettings settings,
    SmartNotificationContext context = const SmartNotificationContext(),
  }) async {
    final plugin = _plugin;
    if (plugin == null) return;
    ensureTimeZonesInitialized();

    try {
      final hasPrepared = context.preparedMealsCount > 0;

      // 1. Comidas diarias (Desayuno, Almuerzo, Cena)
      if (settings.mealsEnabled) {
        final b = buildMealCopy(mealSlot: 0, ctx: context);
        await _scheduleDaily(
          id: breakfastId,
          time: settings.adjustForQuietHours(settings.breakfastTime),
          title: b.title,
          body: b.body,
          details: NotificationDetails(
            android: _mealsChannelDetails(hasPreparedMeal: false),
          ),
          payload: '/cocina?tab=2&meal=0',
        );

        final l = buildMealCopy(mealSlot: 1, ctx: context);
        await _scheduleDaily(
          id: lunchId,
          time: settings.adjustForQuietHours(settings.lunchTime),
          title: l.title,
          body: l.body,
          details: NotificationDetails(
            android: _mealsChannelDetails(hasPreparedMeal: hasPrepared),
          ),
          payload: '/cocina?tab=2&meal=1',
        );

        final d = buildMealCopy(mealSlot: 2, ctx: context);
        await _scheduleDaily(
          id: dinnerId,
          time: settings.adjustForQuietHours(settings.dinnerTime),
          title: d.title,
          body: d.body,
          details: NotificationDetails(
            android: _mealsChannelDetails(hasPreparedMeal: hasPrepared),
          ),
          payload: '/cocina?tab=2&meal=2',
        );
      } else {
        await plugin.cancel(breakfastId);
        await plugin.cancel(lunchId);
        await plugin.cancel(dinnerId);
      }

      // 2. Alerta consolidada de caducidad (Despensa + Comidas Listas)
      if (settings.expiryAlertsEnabled &&
          (context.expiringPantryCount > 0 || context.preparedMealsCount > 0)) {
        final parts = <String>[
          if (context.expiringPantryCount > 0)
            '${context.expiringPantryCount} ingrediente(s) por vencer'
                '${context.expiringPantryNames.isNotEmpty ? ' (${context.expiringPantryNames.take(2).join(', ')})' : ''}',
          if (context.preparedMealsCount > 0)
            '${context.preparedMealsCount} comida(s) lista(s) en refri',
        ];
        await _scheduleDaily(
          id: expiryId,
          time: settings.adjustForQuietHours(settings.expiryAlertTime),
          title: '⚠️ Revisa tu despensa y refri',
          body: '${parts.join(' · ')}. ¡Evita desperdicios hoy!',
          details: NotificationDetails(android: _pantryChannelDetails()),
          payload: context.expiringPantryCount > 0
              ? '/cocina?tab=0'
              : '/cocina?tab=2',
        );
      } else {
        await plugin.cancel(expiryId);
      }

      // 2b. Alerta prioritaria de sobras que vencen en <24h (1h antes del almuerzo)
      if (settings.expiryAlertsEnabled &&
          context.urgentPreparedMealsCount > 0 &&
          context.urgentPreparedMealName != null) {
        final urgentHour = (settings.lunchTime.hour - 1).clamp(9, 13);
        final urgentTime = settings.adjustForQuietHours(
          DailyNotificationTime(urgentHour, settings.lunchTime.minute),
        );
        await _scheduleDaily(
          id: urgentLeftoverId,
          time: urgentTime,
          title: '🥡 Come tus sobras hoy (<24 h)',
          body:
              '"${context.urgentPreparedMealName}" vence pronto en tu refri. Toca "Servir refri" cuando lo calientes.',
          details: NotificationDetails(
            android: _mealsChannelDetails(hasPreparedMeal: true),
          ),
          payload: '/cocina?tab=2',
        );
      } else {
        await plugin.cancel(urgentLeftoverId);
      }

      // 3. Recordatorio de Armario (prendas por lavar, con soporte de días específicos)
      if (settings.laundryReminderEnabled && context.dirtyGarmentsCount > 0) {
        final laundryTime = settings.adjustForQuietHours(settings.laundryTime);
        final allDays = settings.laundryWeekdays.toSet().length >= 7;
        await _zonedScheduleSafe(
          id: laundryId,
          title: '🧺 Tienes ropa por lavar',
          body:
              '${context.dirtyGarmentsCount} prenda(s) esperando lavado en tu Armario.',
          scheduledDate: nextInstanceOfWeekdays(
            settings.laundryWeekdays,
            laundryTime,
          ),
          details: NotificationDetails(
            android: _wardrobeChannelDetails(forLaundry: true),
          ),
          matchDateTimeComponents: allDays
              ? DateTimeComponents.time
              : DateTimeComponents.dayOfWeekAndTime,
          payload: '/armario',
        );
      } else {
        await plugin.cancel(laundryId);
      }

      // 4. Preparación nocturna (remojar menestras / descongelar para el Plan de mañana)
      if (settings.prepNightEnabled && context.tomorrowPrepHints.isNotEmpty) {
        final hints = context.tomorrowPrepHints.take(2).join(' · ');
        await _scheduleDaily(
          id: prepNightId,
          time: settings.adjustForQuietHours(settings.prepNightTime),
          title: '🌙 Prep para el menú de mañana',
          body: '$hints. Dejarlo listo hoy te ahorra tiempo mañana.',
          details: NotificationDetails(
            android: _coachAndPlanChannelDetails(
              actions: const [
                AndroidNotificationAction(
                  NotificationActionIds.openWeeklyPlan,
                  '📅 Ver Plan',
                  showsUserInterface: true,
                ),
                AndroidNotificationAction(
                  NotificationActionIds.snooze30m,
                  '⏰ +30 min',
                  showsUserInterface: false,
                ),
              ],
            ),
          ),
          payload: '/cocina?tab=5',
        );
      } else {
        await plugin.cancel(prepNightId);
      }

      // 5. Cierre nutricional / comidas fuera pendientes (FoodCoach)
      final hasOutsideMeals = context.pendingOutsideMealsCount > 0;
      final needsProteinHint = (context.remainingProteinGrams ?? 0) >= 25;
      if (settings.foodCoachEveningEnabled &&
          (hasOutsideMeals || needsProteinHint)) {
        final body = hasOutsideMeals
            ? 'Tienes ${context.pendingOutsideMealsCount} comida(s) fuera (${context.firstOutsideMealName ?? 'WalletAI'}) por evaluar en FoodCoach.'
            : 'Te faltan ~${context.remainingProteinGrams}g de proteína hoy${context.remainingCalories != null ? ' (saldo ~${context.remainingCalories} kcal)' : ''}. Registra tu cena en FoodCoach.';
        await _scheduleDaily(
          id: foodCoachEveningId,
          time: settings.adjustForQuietHours(settings.foodCoachTime),
          title: hasOutsideMeals
              ? '🍽️ Evalúa tu comida de hoy'
              : '🥗 Cierre nutricional de hoy',
          body: body,
          details: NotificationDetails(
            android: _coachAndPlanChannelDetails(
              actions: const [
                AndroidNotificationAction(
                  NotificationActionIds.openFoodCoach,
                  '📊 Evaluar ahora',
                  showsUserInterface: true,
                ),
                AndroidNotificationAction(
                  NotificationActionIds.snooze30m,
                  '⏰ +30 min',
                  showsUserInterface: false,
                ),
              ],
            ),
          ),
          payload: '/foodcoach',
        );
      } else {
        await plugin.cancel(foodCoachEveningId);
      }

      // 6. Outfit matutino + clima (Armario)
      if (settings.outfitMorningEnabled &&
          (context.ootdSummary != null || context.morningWeatherHint != null)) {
        final parts = <String>[
          if (context.morningWeatherHint != null) context.morningWeatherHint!,
          if (context.ootdSummary != null) 'Sugerido: ${context.ootdSummary}',
        ];
        await _scheduleDaily(
          id: outfitMorningId,
          time: settings.adjustForQuietHours(settings.outfitTime),
          title: '👔 Tu outfit para hoy',
          body: parts.join(' · '),
          details: NotificationDetails(
            android: _wardrobeChannelDetails(forLaundry: false),
          ),
          payload: '/armario',
        );
      } else {
        await plugin.cancel(outfitMorningId);
      }

      // 7. Plan Semanal / Lista de compras (día configurable, por defecto Domingo)
      if (settings.weeklyPlanReminderEnabled &&
          (!context.hasWeeklyPlanThisWeek || context.pendingShoppingCount > 0)) {
        final hasList = context.pendingShoppingCount > 0;
        final title = hasList
            ? '🛒 Tienes ${context.pendingShoppingCount} ítem(s) por comprar'
            : '📅 Arma tu Plan Semanal';
        final body = hasList
            ? 'Revisa tu Lista de compras ordenada por pasillos antes de ir al mercado.'
            : 'Dedica 2 minutos a planear tus comidas de la semana según tu despensa.';
        await _zonedScheduleSafe(
          id: weeklyPlanId,
          title: title,
          body: body,
          scheduledDate: nextInstanceOfWeekdays(
            [settings.weeklyPlanWeekday],
            settings.adjustForQuietHours(settings.weeklyPlanTime),
          ),
          details: NotificationDetails(
            android: _coachAndPlanChannelDetails(
              actions: [
                AndroidNotificationAction(
                  hasList
                      ? NotificationActionIds.openShopping
                      : NotificationActionIds.openWeeklyPlan,
                  hasList ? '🛒 Ver lista' : '📅 Armar plan',
                  showsUserInterface: true,
                ),
              ],
            ),
          ),
          matchDateTimeComponents: DateTimeComponents.dayOfWeekAndTime,
          payload: hasList ? '/cocina?tab=4' : '/cocina?tab=5',
        );
      } else {
        await plugin.cancel(weeklyPlanId);
      }
    } catch (e) {
      debugPrint('[AppNotificationsService] sync error: $e');
    }
  }

  Future<void> _scheduleDaily({
    required int id,
    required DailyNotificationTime time,
    required String title,
    required String body,
    required NotificationDetails details,
    required String payload,
  }) async {
    await _zonedScheduleSafe(
      id: id,
      title: title,
      body: body,
      scheduledDate: nextInstanceOfTime(time),
      details: details,
      matchDateTimeComponents: DateTimeComponents.time,
      payload: payload,
    );
  }

  /// Programa una notificación real para cuando termine el tiempo de cocción.
  Future<void> scheduleCookingTimer({
    required String recipeName,
    required int minutes,
  }) async {
    final plugin = _plugin;
    if (plugin == null || minutes <= 0) return;
    ensureTimeZonesInitialized();
    try {
      final fireAt =
          tz.TZDateTime.now(tz.local).add(Duration(minutes: minutes));
      await _zonedScheduleSafe(
        id: cookingTimerId,
        title: '⏰ ¡Tiempo cumplido en Cocina!',
        body:
            '"$recipeName" ya debería estar listo. Toca para finalizar o guardar sobras.',
        scheduledDate: fireAt,
        details: NotificationDetails(android: _timerChannelDetails()),
        payload: '/cocina?tab=2&action=timer_finish',
      );
    } catch (e) {
      debugPrint('[AppNotificationsService] scheduleCookingTimer error: $e');
    }
  }

  Future<void> cancelCookingTimer() async {
    final plugin = _plugin;
    if (plugin == null) return;
    try {
      await plugin.cancel(cookingTimerId);
    } catch (_) {}
  }

  /// Reprograma una notificación pospuesta desde un botón de acción rápida.
  Future<void> snoozeNotification({
    required int id,
    required String title,
    required String body,
    required Duration delay,
    String? payload,
  }) async {
    final plugin = _plugin;
    if (plugin == null) return;
    ensureTimeZonesInitialized();
    try {
      final fireAt = tz.TZDateTime.now(tz.local).add(delay);
      await _zonedScheduleSafe(
        id: id,
        title: title,
        body: body,
        scheduledDate: fireAt,
        details: const NotificationDetails(android: _mealsChannelSimple),
        payload: payload,
      );
    } catch (e) {
      debugPrint('[AppNotificationsService] snoozeNotification error: $e');
    }
  }

  /// Muestra una notificación inmediata (ej. confirmación de acción en background o evento WalletAI).
  Future<void> showWalletActionNotification({
    required String title,
    required String body,
    required String payload,
    String actionLabel = 'Abrir ahora',
    String actionId = NotificationActionIds.openFoodCoach,
  }) async {
    final plugin = _plugin;
    if (plugin == null) return;
    try {
      await plugin.show(
        walletActionId,
        title,
        body,
        NotificationDetails(
          android: _coachAndPlanChannelDetails(
            actions: [
              AndroidNotificationAction(
                actionId,
                actionLabel,
                showsUserInterface: true,
              ),
            ],
          ),
        ),
        payload: payload,
      );
    } catch (e) {
      debugPrint(
          '[AppNotificationsService] showWalletActionNotification error: $e');
    }
  }

  /// Muestra aviso discreto si falló el respaldo automático o hace >7 días que no se respalda.
  Future<void> showBackupWarningNotification({required String body}) async {
    final plugin = _plugin;
    if (plugin == null) return;
    try {
      await plugin.show(
        backupAlertId,
        '☁️ Revisa tu respaldo de MyLifeOS',
        body,
        const NotificationDetails(android: _mealsChannelSimple),
        payload: '/settings',
      );
    } catch (_) {}
  }

  /// Programa una notificación de prueba para dentro de [delay] (por defecto 10s)
  /// para verificar que llega incluso con la app completamente cerrada.
  Future<bool> scheduleTestNotificationIn({
    Duration delay = const Duration(seconds: 10),
  }) async {
    final plugin = _plugin;
    if (plugin == null) return false;
    ensureTimeZonesInitialized();
    final granted = await requestPermissions();
    if (!granted) return false;
    try {
      final fireAt = tz.TZDateTime.now(tz.local).add(delay);
      await plugin.cancel(testNotificationId + 1);
      await _zonedScheduleSafe(
        id: testNotificationId + 1,
        title: '✅ MyLifeOS activo en segundo plano',
        body:
            'Si ves esto con la app cerrada, tus recordatorios diarios y acciones rápidas funcionan correctamente.',
        scheduledDate: fireAt,
        details: NotificationDetails(android: _timerChannelDetails()),
        payload: '/cocina?tab=2',
      );
      return true;
    } catch (e) {
      debugPrint(
          '[AppNotificationsService] scheduleTestNotificationIn error: $e');
      return false;
    }
  }

  /// Envía una notificación inmediata de prueba para confirmar permisos en Android.
  Future<bool> sendTestNotification() async {
    final plugin = _plugin;
    if (plugin == null) return false;
    final granted = await requestPermissions();
    if (!granted) return false;
    try {
      await plugin.show(
        testNotificationId,
        '✅ Notificaciones activas en MyLifeOS',
        'Recibirás recordatorios con acciones rápidas de comidas, despensa, armario y temporizador.',
        NotificationDetails(
          android: _mealsChannelDetails(hasPreparedMeal: true),
        ),
        payload: '/cocina?tab=2',
      );
      return true;
    } catch (e) {
      debugPrint('[AppNotificationsService] sendTestNotification error: $e');
      return false;
    }
  }
}

class NotificationSettingsNotifier extends Notifier<NotificationSettings> {
  bool _loaded = false;
  Future<void>? _loadFuture;

  @override
  NotificationSettings build() {
    Future.microtask(load);
    return const NotificationSettings();
  }

  Future<void> load() => _loadFuture ??= _readFromPrefs();

  Future<void> _readFromPrefs() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_notifSettingsPrefsKey);
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is Map) {
          state = NotificationSettings.fromJson(
            Map<String, dynamic>.from(decoded),
          );
        }
      }
    } catch (_) {}
    _loaded = true;
  }

  Future<void> update(NotificationSettings next) async {
    if (!_loaded) await load();
    state = next;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_notifSettingsPrefsKey, jsonEncode(next.toJson()));
    } catch (_) {}
    // Nota: la resincronización con el contexto real (despensa, armario, menú)
    // se dispara automáticamente desde el listener en main.dart para no perder
    // alertas contextuales al cambiar una preferencia.
  }
}

final appNotificationsServiceProvider = Provider<AppNotificationsService>(
  (ref) => const AppNotificationsService(),
);

final notificationSettingsProvider =
    NotifierProvider<NotificationSettingsNotifier, NotificationSettings>(
  NotificationSettingsNotifier.new,
);
