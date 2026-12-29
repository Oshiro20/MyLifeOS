import 'dart:async';
import 'dart:convert';
import 'dart:developer' as developer;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:receive_sharing_intent/receive_sharing_intent.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:workmanager/workmanager.dart';
import 'package:go_router/go_router.dart';
import 'package:data/data.dart';
import 'package:finanzas/finanzas.dart';
import 'package:cocina/cocina.dart';
import 'package:armario/armario.dart';
import 'package:foodcoach/foodcoach.dart';
import 'package:settings/settings.dart';
import 'package:core/core.dart';
import 'package:domain/domain.dart';
import 'screens/home_screen.dart';
import 'screens/splash_screen.dart';
import 'screens/onboarding_screen.dart';
import 'services/fcm_update_service.dart';

final _notifications = FlutterLocalNotificationsPlugin();
final _appNotifications = AppNotificationsService(_notifications);
void Function(int tab)? _onSelectCocinaTab;
void Function(String actionId, {String? payload})? _onDispatchUiAction;
Future<void> Function(NotificationResponse response)? _onForegroundNotifAction;
NotificationResponse? _pendingColdStartNotifResponse;

const String _bgNotifTaskName = 'com.mylifeos.background.notifications';
const String _bgNotifUniqueId = 'mylifeos_bg_notifications_id';
const String _bgUpdatesTaskName = 'com.mylifeos.background.updates';
const String _bgUpdatesUniqueId = 'mylifeos_bg_updates_id';
const String _preparedMealsPrefsKey = 'cocina_prepared_meals_v1';
const String _activeCookingSessionPrefsKey = 'cocina_active_cooking_session_v1';
const String _pendingOutsideMealsPrefsKey = 'wallet_pending_outside_meals_v1';
const String _pendingPoultryPrefsKey = 'wallet_pending_poultry_breakdowns_v1';

/// Ejecuta acciones rápidas silenciosas (`showsUserInterface: false`) directamente
/// desde los botones de la notificación, tanto en background como en foreground.
Future<bool> _executeQuickNotificationAction(
  NotificationResponse response, {
  FlutterLocalNotificationsPlugin? pluginOverride,
  AppDatabase? existingDb,
}) async {
  final actionId = response.actionId ?? '';
  if (actionId.isEmpty) return false;

  final plugin = pluginOverride ?? _notifications;
  final service = AppNotificationsService(plugin);

  switch (actionId) {
    case NotificationActionIds.snooze30m:
      await service.snoozeNotification(
        id: response.id ?? AppNotificationsService.lunchId,
        title: '⏰ Recordatorio pospuesto',
        body: 'Han pasado 30 min. Toca para continuar en MyLifeOS.',
        delay: const Duration(minutes: 30),
        payload: response.payload ?? '/cocina?tab=2',
      );
      return true;

    case NotificationActionIds.snooze4h:
      await service.snoozeNotification(
        id: response.id ?? AppNotificationsService.expiryId,
        title: '⚠️ Revisa tu despensa y refri',
        body: 'Recordatorio pospuesto: revisa ingredientes por vencer hoy.',
        delay: const Duration(hours: 4),
        payload: response.payload ?? '/cocina?tab=0',
      );
      return true;

    case NotificationActionIds.snooze24h:
      await service.snoozeNotification(
        id: response.id ?? AppNotificationsService.laundryId,
        title: '🧺 Tienes ropa por lavar',
        body: 'Recordatorio pospuesto desde ayer para tu Armario.',
        delay: const Duration(hours: 24),
        payload: '/armario',
      );
      return true;

    case NotificationActionIds.timerPlus5m:
      var recipeName = 'Tu receta';
      try {
        final prefs = await SharedPreferences.getInstance();
        final raw = prefs.getString(_activeCookingSessionPrefsKey);
        if (raw != null && raw.isNotEmpty) {
          final decoded = jsonDecode(raw);
          if (decoded is Map) {
            final map = Map<String, dynamic>.from(decoded);
            recipeName = map['recipeName']?.toString() ?? recipeName;
            final startedAt =
                DateTime.tryParse(map['startedAt']?.toString() ?? '') ??
                    DateTime.now();
            final elapsed = DateTime.now().difference(startedAt).inMinutes;
            final prevDur =
                (map['estimatedDurationMinutes'] as num?)?.toInt() ?? elapsed;
            map['estimatedDurationMinutes'] =
                (prevDur > elapsed ? prevDur : elapsed) + 5;
            await prefs.setString(
              _activeCookingSessionPrefsKey,
              jsonEncode(map),
            );
          }
        }
      } catch (_) {}
      await service.scheduleCookingTimer(recipeName: recipeName, minutes: 5);
      return true;

    case NotificationActionIds.servePrepared:
      try {
        final prefs = await SharedPreferences.getInstance();
        final raw = prefs.getString(_preparedMealsPrefsKey);
        if (raw != null && raw.isNotEmpty) {
          final decoded = jsonDecode(raw);
          if (decoded is List) {
            final list = decoded
                .whereType<Map>()
                .map((m) => Map<String, dynamic>.from(m))
                .toList();
            final idx = list.indexWhere(
              (m) => ((m['remainingServings'] as num?)?.toDouble() ?? 0) > 0,
            );
            if (idx != -1) {
              final cur =
                  (list[idx]['remainingServings'] as num?)?.toDouble() ?? 1.0;
              final next = (cur - 1.0).clamp(0.0, cur);
              if (next <= 0.01) {
                list.removeAt(idx);
              } else {
                list[idx]['remainingServings'] =
                    double.parse(next.toStringAsFixed(2));
              }
              await prefs.setString(_preparedMealsPrefsKey, jsonEncode(list));
            }
          }
        }
      } catch (_) {}
      await plugin.cancel(AppNotificationsService.urgentLeftoverId);
      return true;

    case NotificationActionIds.laundryDone:
      AppDatabase? localDb;
      try {
        final db = existingDb ?? (localDb = AppDatabase());
        final armarioRepo = ArmarioRepository(db);
        final garments = await armarioRepo.getAllGarments();
        for (final g in garments) {
          if (!g.isClean) {
            await armarioRepo.toggleClean(g.id);
          }
        }
        await plugin.cancel(AppNotificationsService.laundryId);
      } catch (e) {
        developer.log('Background laundryDone error: $e',
            name: 'MyLifeOS.Notifications');
      } finally {
        await localDb?.close();
      }
      return true;
  }

  return false;
}

@pragma('vm:entry-point')
Future<void> _onBackgroundNotificationResponse(
  NotificationResponse response,
) async {
  WidgetsFlutterBinding.ensureInitialized();
  AppNotificationsService.ensureTimeZonesInitialized();
  final bgPlugin = FlutterLocalNotificationsPlugin();
  await bgPlugin.initialize(
    const InitializationSettings(
      android: AndroidInitializationSettings('@mipmap/ic_launcher'),
    ),
  );
  await _executeQuickNotificationAction(response, pluginOverride: bgPlugin);
}

/// Construye el contexto real de notificaciones directamente desde SQLite + SharedPreferences
/// para evitar condiciones de carrera con providers aún cargando y poder usarse en WorkManager.
Future<SmartNotificationContext> _buildSmartNotificationContextFromDb(
  AppDatabase db,
) async {
  final cocinaRepo = CocinaRepository(db);
  final armarioRepo = ArmarioRepository(db);

  final allIngredients = await cocinaRepo.getAllIngredients();
  final rawPantry = allIngredients
      .where((i) =>
          i.subCategory != 'Porción guardada' && i.subCategory != 'Extra listo')
      .toList();
  final expiringItems =
      rawPantry.where((i) => i.isExpiringSoon || i.isExpired).toList();

  final garments = await armarioRepo.getAllGarments();
  final dirtyCount = garments.where((g) => !g.isClean).length;
  final cleanGarments = garments.where((g) => g.isClean).toList();

  final recipes = await cocinaRepo.getAllRecipes();
  final weeklyEntries = await cocinaRepo.getWeeklyMenu();
  final shoppingItems = await cocinaRepo.getShoppingList();
  final pendingShoppingCount = shoppingItems.where((i) => !i.bought).length;

  final now = DateTime.now();
  final today = now.weekday;
  final tomorrow = (today % 7) + 1;

  Recipe? recipeFor(int weekday, int mealType) {
    final entry = weeklyEntries
        .where((e) => e.dayOfWeek == weekday && e.mealType == mealType)
        .firstOrNull;
    if (entry == null) return null;
    return recipes.where((r) => r.id == entry.recipeId).firstOrNull;
  }

  // Preparación nocturna para mañana: menestras por remojar o insumos en congelador
  final tomorrowPrepHints = <String>[];
  final legumeRegex = RegExp(
    r'\b(lentej|frijol|frejol|garbanz|pallar|alverja|menestra|poroto|haba)\b',
    caseSensitive: false,
  );
  final frozenPantry = rawPantry
      .where((i) => (i.storageArea ?? '').toLowerCase().contains('congel'))
      .toList();
  for (final slot in const [0, 1, 2]) {
    final r = recipeFor(tomorrow, slot);
    if (r == null) continue;
    final text = IngredientMatcher.normalizeText(
      '${r.name} ${r.ingredients.map((i) => i.ingredientName).join(' ')}',
    );
    if (legumeRegex.hasMatch(text)) {
      final hint = 'Remojar menestra para "${r.name}"';
      if (!tomorrowPrepHints.contains(hint)) tomorrowPrepHints.add(hint);
    }
    for (final frozen in frozenPantry) {
      final fNorm = IngredientMatcher.normalizeText(frozen.name);
      if (fNorm.isNotEmpty && text.contains(fNorm)) {
        final hint = 'Descongelar ${frozen.name} para "${r.name}"';
        if (!tomorrowPrepHints.contains(hint)) tomorrowPrepHints.add(hint);
      }
    }
  }

  int preparedCount = 0;
  String? firstPreparedName;
  int urgentPreparedCount = 0;
  String? urgentPreparedName;
  int pendingOutsideCount = 0;
  String? firstOutsideName;
  int pendingPoultryCount = 0;
  int? remainingProtein;
  int? remainingCalories;

  try {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_preparedMealsPrefsKey);
    if (raw != null && raw.isNotEmpty) {
      final list = jsonDecode(raw);
      if (list is List) {
        final active = list
            .whereType<Map>()
            .where(
                (m) => ((m['remainingServings'] as num?)?.toDouble() ?? 0) > 0)
            .toList();
        preparedCount = active.length;
        if (active.isNotEmpty) {
          firstPreparedName = active.first['recipeName']?.toString();
        }
        for (final m in active) {
          final exp = DateTime.tryParse(m['expiresAt']?.toString() ?? '');
          if (exp != null &&
              exp.isAfter(now) &&
              exp.difference(now).inHours <= 24) {
            urgentPreparedCount++;
            urgentPreparedName ??= m['recipeName']?.toString();
          }
        }
      }
    }

    final rawOutside = prefs.getString(_pendingOutsideMealsPrefsKey);
    if (rawOutside != null && rawOutside.isNotEmpty) {
      final decoded = jsonDecode(rawOutside);
      if (decoded is List) {
        final list = decoded.whereType<Map>().toList();
        pendingOutsideCount = list.length;
        if (list.isNotEmpty) {
          firstOutsideName = list.first['mealName']?.toString();
        }
      }
    }

    final rawPoultry = prefs.getString(_pendingPoultryPrefsKey);
    if (rawPoultry != null && rawPoultry.isNotEmpty) {
      final decoded = jsonDecode(rawPoultry);
      if (decoded is List) {
        pendingPoultryCount = decoded.length;
      }
    }

    // Calcular saldo nutricional de hoy (si hay perfil corporal o comidas registradas)
    final bodyRaw = prefs.getString('mylifeos_body_composition_profile_v1');
    if (bodyRaw != null && bodyRaw.isNotEmpty) {
      final bodyMap = jsonDecode(bodyRaw);
      if (bodyMap is Map) {
        final profile = BodyCompositionProfile.fromJson(
          Map<String, dynamic>.from(bodyMap),
        );
        final targets = BodyNutritionCalculator.calculateTargets(profile);
        if (targets.isPersonalized) {
          final fcRepo = FoodCoachRepository(
            db,
            GeminiService(
              connectivity: ConnectivityService(),
              cache: OfflineCacheService(),
            ),
          );
          final stats = await fcRepo.getWeeklyStats();
          final budget = DailyMacroBudget(
            targets: targets,
            consumedCalories: stats.todayCalories,
            consumedProtein: stats.todayProtein,
            consumedCarbs: stats.todayCarbs,
            consumedFat: stats.todayFat,
          );
          remainingProtein = budget.remainingProtein.round();
          remainingCalories = budget.remainingCalories.round();
        }
      }
    }
  } catch (_) {}

  String? ootdSummary;
  if (cleanGarments.length >= 2) {
    final top = cleanGarments
        .where((g) =>
            g.type == GarmentType.shirt ||
            g.type == GarmentType.tshirt ||
            g.type == GarmentType.polo ||
            g.type == GarmentType.hoodie ||
            g.type == GarmentType.sweater)
        .firstOrNull;
    final bottom = cleanGarments
        .where((g) =>
            g.type == GarmentType.pants ||
            g.type == GarmentType.jeans ||
            g.type == GarmentType.shorts)
        .firstOrNull;
    if (top != null && bottom != null) {
      ootdSummary = '${top.name} + ${bottom.name}';
    }
  }

  return SmartNotificationContext(
    expiringPantryCount: expiringItems.length,
    expiringPantryNames: expiringItems.map((e) => e.name).toList(),
    preparedMealsCount: preparedCount,
    firstPreparedMealName: firstPreparedName,
    urgentPreparedMealsCount: urgentPreparedCount,
    urgentPreparedMealName: urgentPreparedName,
    dirtyGarmentsCount: dirtyCount,
    todayBreakfastName: recipeFor(today, 0)?.name,
    todayLunchName: recipeFor(today, 1)?.name,
    todayDinnerName: recipeFor(today, 2)?.name,
    tomorrowPrepHints: tomorrowPrepHints,
    pendingOutsideMealsCount: pendingOutsideCount,
    firstOutsideMealName: firstOutsideName,
    remainingProteinGrams: remainingProtein,
    remainingCalories: remainingCalories,
    pendingShoppingCount: pendingShoppingCount,
    hasWeeklyPlanThisWeek: weeklyEntries.isNotEmpty,
    ootdSummary: ootdSummary,
    pendingPoultryCount: pendingPoultryCount,
  );
}

@pragma('vm:entry-point')
void _myLifeOSBackgroundDispatcher() {
  Workmanager().executeTask((task, inputData) async {
    WidgetsFlutterBinding.ensureInitialized();

    if (task == AutoBackupService.workmanagerTaskName) {
      AppDatabase? bgDb;
      try {
        bgDb = AppDatabase();
        final backupService = BackupService(
          checkpointDbFn: () => bgDb!.checkpointWal(),
        );
        final ok = await AutoBackupService.runScheduledBackup(backupService);
        if (!ok) {
          final bgPlugin = FlutterLocalNotificationsPlugin();
          await bgPlugin.initialize(
            const InitializationSettings(
              android: AndroidInitializationSettings('@mipmap/ic_launcher'),
            ),
          );
          await AppNotificationsService(bgPlugin).showBackupWarningNotification(
            body:
                'El respaldo automático de hoy no pudo completarse. Toca para revisar en Ajustes.',
          );
        }
        return Future.value(ok);
      } catch (e) {
        developer.log('Background auto-backup error: $e',
            name: 'MyLifeOS.AutoBackup');
        return Future.value(false);
      } finally {
        await bgDb?.close();
      }
    }

    if (task == _bgUpdatesTaskName) {
      try {
        final bgPlugin = FlutterLocalNotificationsPlugin();
        await bgPlugin.initialize(
          const InitializationSettings(
            android: AndroidInitializationSettings('@mipmap/ic_launcher'),
          ),
        );
        await MyLifeOSUpdateNotifier(bgPlugin)
            .checkForUpdates(rethrowOnNetworkError: true);
        await WalletUpdateNotifier(bgPlugin)
            .checkForUpdates(rethrowOnNetworkError: true);
        return Future.value(true);
      } catch (e) {
        developer.log('Background updates check retry: $e',
            name: 'MyLifeOS.Updates');
        return Future.value(false);
      }
    }

    if (task != _bgNotifTaskName) return Future.value(true);

    AppDatabase? bgDb;
    try {
      AppNotificationsService.ensureTimeZonesInitialized();
      final bgPlugin = FlutterLocalNotificationsPlugin();
      await bgPlugin.initialize(
        const InitializationSettings(
          android: AndroidInitializationSettings('@mipmap/ic_launcher'),
        ),
      );

      bgDb = AppDatabase();
      final settings = await AppNotificationsService.loadPersistedSettings();
      final ctx = await _buildSmartNotificationContextFromDb(bgDb);
      await AppNotificationsService(bgPlugin).syncScheduledNotifications(
        settings: settings,
        context: ctx,
      );

      // Revisar salud del respaldo automático (>7 días sin respaldo exitoso)
      try {
        if (await AutoBackupService.isEnabled()) {
          final info = await AutoBackupService.getLastRunInfo();
          final lastDt = info.lastRunIso != null
              ? DateTime.tryParse(info.lastRunIso!)
              : null;
          if (lastDt != null && DateTime.now().difference(lastDt).inDays >= 7) {
            await AppNotificationsService(bgPlugin)
                .showBackupWarningNotification(
              body:
                  'Han pasado más de 7 días desde tu último respaldo automático.',
            );
          }
        }
      } catch (_) {}

      // Revisar actualizaciones también con la app cerrada (silencioso si no hay red)
      try {
        await MyLifeOSUpdateNotifier(bgPlugin).checkForUpdates();
        await WalletUpdateNotifier(bgPlugin).checkForUpdates();
      } catch (_) {}

      return Future.value(true);
    } catch (e) {
      developer.log('Background task error: $e', name: 'MyLifeOS.Background');
      return Future.value(false);
    } finally {
      await bgDb?.close();
    }
  });
}

// ── Router ───────────────────────────────────────────────────────────────────
final _router = GoRouter(
  initialLocation: '/splash',
  routes: [
    // Splash y onboarding fuera del ShellRoute (sin bottom nav)
    GoRoute(
      path: '/splash',
      builder: (context, state) => const SplashScreen(),
    ),
    GoRoute(
      path: '/onboarding',
      builder: (context, state) => const OnboardingScreen(),
    ),
    StatefulShellRoute.indexedStack(
      builder: (context, state, navigationShell) =>
          _AppShell(navigationShell: navigationShell),
      branches: [
        StatefulShellBranch(routes: [
          GoRoute(
            path: '/home',
            builder: (context, state) => const HomeScreen(),
          ),
        ]),
        StatefulShellBranch(routes: [
          GoRoute(
            path: '/armario',
            builder: (context, state) => const ArmarioScreen(),
          ),
        ]),
        StatefulShellBranch(routes: [
          GoRoute(
            path: '/cocina',
            builder: (context, state) => const CocinaScreen(),
            routes: [
              GoRoute(
                path: 'import',
                builder: (context, state) => const RecipeImporterScreen(),
              ),
              GoRoute(
                path: 'weekly-plan',
                builder: (context, state) => const WeeklyPlanScreen(),
              ),
            ],
          ),
        ]),
        StatefulShellBranch(routes: [
          GoRoute(
            path: '/finanzas',
            builder: (context, state) => const FinanzasScreen(),
          ),
        ]),
        StatefulShellBranch(routes: [
          GoRoute(
            path: '/foodcoach',
            builder: (context, state) => const FoodCoachScreen(),
          ),
        ]),
        StatefulShellBranch(routes: [
          GoRoute(
            path: '/settings',
            builder: (context, state) => const SettingsScreen(),
          ),
        ]),
      ],
    ),
  ],
);

// ── Entry Point ──────────────────────────────────────────────────────────────
final _db = AppDatabase();

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Configurar manejo de errores global
  FlutterError.onError = (details) {
    FlutterError.presentError(details);
    developer.log(
      'Flutter Error: ${details.exception}',
      name: 'MyLifeOS.Error',
      error: details.exception,
      stackTrace: details.stack,
    );
  };

  // Capturar errores de Zone (errores asíncronos no manejados)
  runZonedGuarded(
    () async {
      // Inicializar zonas horarias y notificaciones locales con handler de navegación y acciones rápidas
      AppNotificationsService.ensureTimeZonesInitialized();
      await _notifications.initialize(
        const InitializationSettings(
          android: AndroidInitializationSettings('@mipmap/ic_launcher'),
        ),
        onDidReceiveNotificationResponse: (NotificationResponse response) {
          final handler = _onForegroundNotifAction;
          if (handler != null) {
            unawaited(handler(response));
          } else {
            _pendingColdStartNotifResponse = response;
          }
        },
        onDidReceiveBackgroundNotificationResponse:
            _onBackgroundNotificationResponse,
      );

      // Capturar notificación que abrió la app en frío (cold start)
      try {
        final launchDetails =
            await _notifications.getNotificationAppLaunchDetails();
        if (launchDetails?.didNotificationLaunchApp == true &&
            launchDetails?.notificationResponse != null) {
          _pendingColdStartNotifResponse = launchDetails!.notificationResponse;
        }
      } catch (_) {}

      unawaited(_appNotifications.requestPermissions());

      // Inicializar backup automático y tarea periódica de notificaciones en segundo plano
      AutoBackupService.onScheduleChanged = (enabled, destination) async {
        try {
          if (enabled) {
            await Workmanager().registerPeriodicTask(
              AutoBackupService.workmanagerUniqueId,
              AutoBackupService.workmanagerTaskName,
              frequency: const Duration(hours: 24),
              constraints: Constraints(
                networkType: destination == 'local'
                    ? NetworkType.notRequired
                    : NetworkType.connected,
              ),
              existingWorkPolicy: ExistingPeriodicWorkPolicy.replace,
            );
          } else {
            await Workmanager()
                .cancelByUniqueName(AutoBackupService.workmanagerUniqueId);
          }
        } catch (e) {
          developer.log('AutoBackup schedule error: $e',
              name: 'MyLifeOS.AutoBackup');
        }
      };
      await AutoBackupService.initialize();
      try {
        await Workmanager().initialize(_myLifeOSBackgroundDispatcher);
        await Workmanager().registerPeriodicTask(
          _bgNotifUniqueId,
          _bgNotifTaskName,
          frequency: const Duration(hours: 12),
          constraints: Constraints(networkType: NetworkType.notRequired),
          existingWorkPolicy: ExistingPeriodicWorkPolicy.keep,
        );
        // Tarea dedicada de actualizaciones cada 2h con internet obligatorio y reintento exponencial
        await Workmanager().registerPeriodicTask(
          _bgUpdatesUniqueId,
          _bgUpdatesTaskName,
          frequency: const Duration(hours: 2),
          constraints: Constraints(networkType: NetworkType.connected),
          backoffPolicy: BackoffPolicy.exponential,
          backoffPolicyDelay: const Duration(minutes: 15),
          existingWorkPolicy: ExistingPeriodicWorkPolicy.update,
        );
        if (await AutoBackupService.isEnabled()) {
          final dest = await AutoBackupService.getDestination();
          await Workmanager().registerPeriodicTask(
            AutoBackupService.workmanagerUniqueId,
            AutoBackupService.workmanagerTaskName,
            frequency: const Duration(hours: 24),
            constraints: Constraints(
              networkType: dest == 'local'
                  ? NetworkType.notRequired
                  : NetworkType.connected,
            ),
            existingWorkPolicy: ExistingPeriodicWorkPolicy.keep,
          );
        }
      } catch (e) {
        developer.log('Workmanager init error: $e',
            name: 'MyLifeOS.Background');
      }

      // Verificar actualizaciones de WalletAI en background
      WalletUpdateNotifier(_notifications).checkForUpdates();
      // Verificar actualizaciones de MyLifeOS en background
      MyLifeOSUpdateNotifier(_notifications).checkForUpdates();
      // Activar avisos instantáneos vía FCM (silencioso si aún falta google-services.json)
      unawaited(
        FcmUpdateService.initialize(onNavigate: (route) => _router.go(route)),
      );

      runApp(
        ProviderScope(
          overrides: [
            appNotificationsServiceProvider
                .overrideWithValue(_appNotifications),
            cocinaRepositoryProvider.overrideWithValue(CocinaRepository(_db)),
            armarioRepositoryProvider.overrideWithValue(ArmarioRepository(_db)),
            foodCoachRepositoryProvider.overrideWith(
                (ref) => FoodCoachRepository(_db, ref.watch(geminiProvider))),
            pantryIngredientsFeedProvider.overrideWith(
                (ref) => ref.read(cocinaRepositoryProvider).getAllIngredients),
            recipesFeedProvider.overrideWith(
                (ref) => ref.read(cocinaRepositoryProvider).getAllRecipes),
            todayMealStatsFeedProvider.overrideWith(
                (ref) => ref.read(foodCoachRepositoryProvider).getWeeklyStats),
            // Register cocina providers
            inventoryProvider.overrideWith(InventoryNotifier.new),
            recipesProvider.overrideWith(RecipesNotifier.new),
            walletPantryDirectImportProvider.overrideWith((ref) =>
                ref.read(inventoryProvider.notifier).importGroceryCandidates),
            // Real clear-all-data callback for SettingsScreen
            clearAllDataCallbackProvider.overrideWith((ref) => () async {
                  await _db.clearAllUserData();
                  ref.invalidate(armarioProvider);
                  ref.invalidate(inventoryProvider);
                  ref.invalidate(recipesProvider);
                  ref.invalidate(foodCoachProvider);
                  ref.invalidate(whatCanICookProvider);
                  ref.invalidate(walletSummaryProvider);
                  ref.read(aiChatProvider.notifier).clearHistory();
                }),
            // BackupService wired with WAL checkpoint and DB close callbacks
            backupServiceProvider.overrideWith((ref) => BackupService(
                  checkpointDbFn: () => _db.checkpointWal(),
                  closeDbFn: () => _db.close(),
                )),
          ],
          child: const MyLifeOSApp(),
        ),
      );
    },
    (error, stackTrace) {
      developer.log(
        'Uncaught Zone Error: $error',
        name: 'MyLifeOS.Error',
        error: error,
        stackTrace: stackTrace,
      );
    },
  );
}

class MyLifeOSApp extends ConsumerStatefulWidget {
  const MyLifeOSApp({super.key});

  @override
  ConsumerState<MyLifeOSApp> createState() => _MyLifeOSAppState();
}

class _MyLifeOSAppState extends ConsumerState<MyLifeOSApp>
    with WidgetsBindingObserver {
  final GlobalKey<ScaffoldMessengerState> _scaffoldMessengerKey =
      GlobalKey<ScaffoldMessengerState>();
  StreamSubscription? _intentDataStreamSubscription;
  Timer? _notifSyncDebounce;
  bool _runningWalletAutoSync = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _onSelectCocinaTab = (tab) {
      if (mounted) ref.read(cocinaTabProvider.notifier).setTab(tab);
    };
    _onDispatchUiAction = (actionId, {String? payload}) {
      if (mounted) {
        ref
            .read(pendingUiActionProvider.notifier)
            .dispatch(actionId, payload: payload);
      }
    };
    _onForegroundNotifAction = _handleNotificationResponse;
    _scheduleNotificationsSync();

    // Si la app se abrió en frío desde una notificación, navegar directo a su destino
    final coldLaunch = _pendingColdStartNotifResponse;
    if (coldLaunch != null) {
      _pendingColdStartNotifResponse = null;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_handleNotificationResponse(coldLaunch));
      });
    }

    // Listen to media sharing incoming links while the app is in memory
    _intentDataStreamSubscription = ReceiveSharingIntent.instance
        .getMediaStream()
        .listen((List<SharedMediaFile> value) {
      _handleSharedMedia(value);
    });

    // Listen to media sharing incoming links when the app is closed
    ReceiveSharingIntent.instance
        .getInitialMedia()
        .then((List<SharedMediaFile> value) {
      _handleSharedMedia(value);
    });
  }

  Future<void> _handleNotificationResponse(
    NotificationResponse response,
  ) async {
    final actionId = response.actionId ?? '';
    final payload = response.payload ?? '';

    // 1. Acciones rápidas silenciosas (si llegan con la app abierta)
    if (actionId == NotificationActionIds.snooze30m ||
        actionId == NotificationActionIds.snooze4h ||
        actionId == NotificationActionIds.snooze24h ||
        actionId == NotificationActionIds.timerPlus5m ||
        actionId == NotificationActionIds.servePrepared ||
        actionId == NotificationActionIds.laundryDone) {
      await _executeQuickNotificationAction(response, existingDb: _db);
      if (!mounted) return;
      if (actionId == NotificationActionIds.timerPlus5m) {
        ref.read(cookingSessionProvider.notifier).extendTimerMinutes(5);
      } else if (actionId == NotificationActionIds.servePrepared) {
        ref.invalidate(preparedMealsProvider);
      } else if (actionId == NotificationActionIds.laundryDone) {
        ref.invalidate(armarioProvider);
      }
      _scheduleNotificationsSync();
      return;
    }

    // 2. Acciones rápidas que abren una pantalla o flujo directo
    switch (actionId) {
      case 'open_update_mylifeos':
        _router.go('/home');
        return;
      case 'open_update_walletai':
        _router.go('/finanzas');
        return;
      case NotificationActionIds.rescueRecipes:
        _onSelectCocinaTab?.call(0);
        _onDispatchUiAction?.call(NotificationActionIds.rescueRecipes);
        _router.go('/cocina');
        return;
      case NotificationActionIds.timerFinish:
        _onDispatchUiAction?.call(NotificationActionIds.timerFinish);
        _router.go('/cocina');
        return;
      case NotificationActionIds.cookNow:
        _onSelectCocinaTab?.call(2);
        _router.go('/cocina');
        return;
      case NotificationActionIds.openFoodCoach:
        _router.go('/foodcoach');
        return;
      case NotificationActionIds.openShopping:
        _onSelectCocinaTab?.call(4);
        _router.go('/cocina');
        return;
      case NotificationActionIds.openWeeklyPlan:
        _onSelectCocinaTab?.call(5);
        _router.go('/cocina');
        return;
      case NotificationActionIds.openArmario:
        _router.go('/armario');
        return;
    }

    // 3. Navegación por payload estándar
    if (payload == 'update_walletai') {
      _router.go('/finanzas');
    } else if (payload == 'update_mylifeos') {
      _router.go('/home');
    } else if (payload.startsWith('/cocina')) {
      final uri = Uri.tryParse(payload);
      final tab = int.tryParse(uri?.queryParameters['tab'] ?? '');
      final action = uri?.queryParameters['action'];
      if (tab != null) _onSelectCocinaTab?.call(tab);
      if (action != null && action.isNotEmpty) {
        _onDispatchUiAction?.call(action, payload: payload);
      }
      _router.go('/cocina');
    } else if (payload.startsWith('/')) {
      _router.go(payload);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) {
      ref.invalidate(walletSummaryProvider);
      _scheduleNotificationsSync();
    }
  }

  void _scheduleNotificationsSync() {
    _notifSyncDebounce?.cancel();
    _notifSyncDebounce = Timer(const Duration(milliseconds: 900), () {
      if (!mounted) return;
      unawaited(_syncSmartNotifications());
    });
  }

  Future<void> _syncSmartNotifications() async {
    try {
      await ref.read(notificationSettingsProvider.notifier).load();
      final settings = ref.read(notificationSettingsProvider);
      final context = await _buildSmartNotificationContextFromDb(_db);

      await ref
          .read(appNotificationsServiceProvider)
          .syncScheduledNotifications(
            settings: settings,
            context: context,
          );
    } catch (e) {
      developer.log('Smart notifications sync error: $e',
          name: 'MyLifeOS.Notifications');
    }
  }

  Future<void> _autoSyncWalletPurchases(WalletSummary summary) async {
    if (_runningWalletAutoSync || !mounted) return;
    _runningWalletAutoSync = true;
    try {
      final bridge = ref.read(walletGroceryBridgeProvider);
      final gemini = ref.read(geminiProvider);
      final batch = await bridge.extractPendingAutoSyncBatch(
        summary,
        aiClassifier: gemini.classifyWalletTransactionsJson,
      );
      if (batch.baselineJustInitialized) return;
      if (!batch.hasAny) {
        for (final key in batch.allProcessedKeys) {
          await bridge.markTxProcessed(key);
        }
        return;
      }

      final addedLabels = <String>[];

      if (batch.outsideMeals.isNotEmpty) {
        await ref
            .read(pendingOutsideMealsProvider.notifier)
            .enqueue(batch.outsideMeals);
        addedLabels.add(
          '🍽️ FoodCoach: ${batch.outsideMeals.first.mealName}',
        );
        unawaited(
          ref
              .read(appNotificationsServiceProvider)
              .showWalletActionNotification(
                title: '🍽️ Comida fuera detectada (WalletAI)',
                body:
                    '¿Evaluamos "${batch.outsideMeals.first.mealName}" en FoodCoach?',
                payload: '/foodcoach',
                actionLabel: '📊 Evaluar',
                actionId: NotificationActionIds.openFoodCoach,
              ),
        );
      }

      if (batch.poultryBreakdowns.isNotEmpty) {
        await ref
            .read(pendingPoultryBreakdownsProvider.notifier)
            .enqueue(batch.poultryBreakdowns);
        addedLabels.add(
          '🍗 ${batch.poultryBreakdowns.first.itemName}: toca Despensa para dividir en presas',
        );
        unawaited(
          ref
              .read(appNotificationsServiceProvider)
              .showWalletActionNotification(
                title: '🍗 Pollo detectado en WalletAI',
                body:
                    'Divide "${batch.poultryBreakdowns.first.itemName}" en presas dentro de tu Despensa.',
                payload: '/cocina?tab=0',
                actionLabel: '🍗 Abrir Despensa',
                actionId: NotificationActionIds.rescueRecipes,
              ),
        );
      }

      if (batch.groceries.isNotEmpty) {
        final count = await ref
            .read(inventoryProvider.notifier)
            .importGroceryCandidates(batch.groceries);
        if (count > 0) {
          final names =
              batch.groceries.map((g) => g.itemName).take(2).join(', ');
          addedLabels.add(
            '🛒 Despensa: $names${batch.groceries.length > 2 ? ' (+${batch.groceries.length - 2})' : ''}',
          );
        }
      }

      if (batch.wardrobe.isNotEmpty) {
        final armarioState = ref.read(armarioProvider);
        final armarioNotifier = ref.read(armarioProvider.notifier);
        final existingNames = armarioState.garments
            .map((g) => g.name.trim().toLowerCase())
            .toSet();
        int wardrobeCount = 0;
        for (final w in batch.wardrobe) {
          if (existingNames.contains(w.itemName.trim().toLowerCase())) continue;
          final idx =
              w.garmentTypeIndex.clamp(0, GarmentType.values.length - 1);
          await armarioNotifier.addGarment(WardrobeGarment(
            id: 'wal_${DateTime.now().microsecondsSinceEpoch}_$wardrobeCount',
            name: w.itemName,
            type: GarmentType.values[idx],
            primaryColor: '#4A5568',
            price: w.price,
            addedAt: DateTime.now(),
          ));
          existingNames.add(w.itemName.trim().toLowerCase());
          wardrobeCount++;
        }
        if (wardrobeCount > 0) {
          addedLabels.add(
            '👕 Armario: ${batch.wardrobe.first.itemName}',
          );
        }
      }

      if (batch.appliances.isNotEmpty) {
        int appCount = 0;
        for (final a in batch.appliances) {
          final inserted = await _db.upsertApplianceIfMissing(
            id: 'app_${DateTime.now().microsecondsSinceEpoch}_$appCount',
            name: a.name,
            type: a.type,
          );
          if (inserted) appCount++;
        }
        if (appCount > 0) {
          addedLabels.add(
            '🍳 Utensilio: ${batch.appliances.first.name}',
          );
        }
      }

      for (final key in batch.allProcessedKeys) {
        await bridge.markTxProcessed(key);
      }
      ref.read(walletPendingGroceryRefreshProvider.notifier).bump();

      if (addedLabels.isNotEmpty && mounted) {
        _scaffoldMessengerKey.currentState?.showSnackBar(
          SnackBar(
            content: Text('WalletAI → ${addedLabels.join(' · ')}'),
            backgroundColor: const Color(0xFF00C896),
            duration: const Duration(seconds: 4),
          ),
        );
      }
    } catch (e) {
      developer.log('WalletAI auto-sync error: $e', name: 'MyLifeOS.Wallet');
    } finally {
      _runningWalletAutoSync = false;
    }
  }

  void _handleSharedMedia(List<SharedMediaFile> value) {
    if (value.isNotEmpty) {
      final rawText = value.first.path.trim(); // Url/Text defaults to path
      ReceiveSharingIntent.instance.reset();
      if (rawText.isEmpty || rawText.length > 2048) return;
      final urlMatch = RegExp(r'https://[^\s]+', caseSensitive: false)
          .firstMatch(rawText);
      if (urlMatch == null) return;
      final uri = Uri.tryParse(urlMatch.group(0)!);
      final host = uri?.host.toLowerCase() ?? '';
      const allowedHosts = [
        'tiktok.com',
        'instagram.com',
        'youtube.com',
        'youtu.be',
        'facebook.com',
        'fb.watch',
      ];
      final isAllowed = uri != null &&
          uri.scheme == 'https' &&
          allowedHosts.any((h) => host == h || host.endsWith('.$h'));
      if (!isAllowed) return;
      final cleanUrl = uri.toString();
      _router.go('/cocina/import');
      Future.delayed(const Duration(milliseconds: 500), () {
        if (!mounted) return;
        ref.read(recipeImportProvider.notifier).importFromTikTokUrl(cleanUrl);
      });
    }
  }

  @override
  void dispose() {
    _notifSyncDebounce?.cancel();
    _onSelectCocinaTab = null;
    _onDispatchUiAction = null;
    _onForegroundNotifAction = null;
    WidgetsBinding.instance.removeObserver(this);
    _intentDataStreamSubscription?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<AsyncValue<WalletSummary?>>(walletSummaryProvider, (_, next) {
      final summary = next.asData?.value;
      if (summary != null) {
        unawaited(_autoSyncWalletPurchases(summary));
      }
    });
    ref.listen<NotificationSettings>(
        notificationSettingsProvider, (_, __) => _scheduleNotificationsSync());
    ref.listen<InventoryState>(
        inventoryProvider, (_, __) => _scheduleNotificationsSync());
    ref.listen<List<PreparedMeal>>(
        preparedMealsProvider, (_, __) => _scheduleNotificationsSync());
    ref.listen<ArmarioState>(
        armarioProvider, (_, __) => _scheduleNotificationsSync());
    ref.listen<WeeklyMenuState>(
        weeklyMenuProvider, (_, __) => _scheduleNotificationsSync());
    ref.listen<List<PendingOutsideMeal>>(
        pendingOutsideMealsProvider, (_, __) => _scheduleNotificationsSync());
    ref.listen<List<PendingPoultryBreakdown>>(pendingPoultryBreakdownsProvider,
        (_, __) => _scheduleNotificationsSync());
    ref.listen<int>(todayMacrosRefreshTickProvider,
        (_, __) => _scheduleNotificationsSync());
    final themeMode = ref.watch(themeModeProvider);
    return MaterialApp.router(
      title: 'MyLifeOS',
      scaffoldMessengerKey: _scaffoldMessengerKey,
      debugShowCheckedModeBanner: false,
      locale: const Locale('es'),
      supportedLocales: const [Locale('es'), Locale('en')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      theme: _buildLightTheme(),
      darkTheme: _buildDarkTheme(),
      themeMode: themeMode,
      routerConfig: _router,
    );
  }

  // ── Emerald Night (modo oscuro) ──────────────────────────────────────────
  ThemeData _buildDarkTheme() => ThemeData(
        useMaterial3: true,
        brightness: Brightness.dark,
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF00C896),
          brightness: Brightness.dark,
          surface: const Color(0xFF0A0F0D),
          primary: const Color(0xFF00C896),
          secondary: const Color(0xFFE0F7F0),
          tertiary: const Color(0xFFFF6B6B),
          onSurface: const Color(0xFFF0FFF8),
        ),
        scaffoldBackgroundColor: const Color(0xFF0A0F0D),
        appBarTheme: const AppBarTheme(
          backgroundColor: Color(0xFF0F1A14),
          elevation: 0,
          titleTextStyle: TextStyle(
            color: Color(0xFFF0FFF8),
            fontSize: 20,
            fontWeight: FontWeight.w700,
          ),
          iconTheme: IconThemeData(color: Color(0xFF00C896)),
        ),
        navigationBarTheme: NavigationBarThemeData(
          backgroundColor: const Color(0xFF0F1A14),
          indicatorColor: const Color(0x3300C896),
          labelTextStyle: WidgetStateProperty.all(
            const TextStyle(color: Color(0xFFA8C5B8), fontSize: 11),
          ),
          iconTheme: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.selected)) {
              return const IconThemeData(color: Color(0xFF00C896));
            }
            return const IconThemeData(color: Color(0xFFA8C5B8));
          }),
        ),
        cardColor: const Color(0xFF152019),
        dividerColor: const Color(0xFF00C896).withValues(alpha: 0.1),
        textTheme: const TextTheme(
          bodyMedium: TextStyle(color: Color(0xFFA8C5B8)),
          bodyLarge: TextStyle(color: Color(0xFFF0FFF8)),
          titleLarge:
              TextStyle(color: Color(0xFFF0FFF8), fontWeight: FontWeight.w700),
        ),
        floatingActionButtonTheme: const FloatingActionButtonThemeData(
          backgroundColor: Color(0xFF00C896),
          foregroundColor: Color(0xFF0A0F0D),
        ),
        elevatedButtonTheme: ElevatedButtonThemeData(
          style: ElevatedButton.styleFrom(
            backgroundColor: const Color(0xFF00C896),
            foregroundColor: const Color(0xFF0A0F0D),
          ),
        ),
        filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(
            backgroundColor: const Color(0xFF00C896),
            foregroundColor: const Color(0xFF0A0F0D),
          ),
        ),
        chipTheme: ChipThemeData(
          backgroundColor: const Color(0xFF152019),
          selectedColor: const Color(0xFF00C896).withValues(alpha: 0.2),
          labelStyle: const TextStyle(color: Color(0xFFA8C5B8)),
          side: const BorderSide(color: Color(0xFF00C896), width: 0.5),
        ),
      );

  // ── Emerald Day (modo claro — contraste WCAG AA) ─────────────────────────
  ThemeData _buildLightTheme() => ThemeData(
        useMaterial3: true,
        brightness: Brightness.light,
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF00795A),
          brightness: Brightness.light,
          surface: const Color(0xFFF4FBF8),
          primary: const Color(0xFF00795A),
          onPrimary: Colors.white,
          secondary: const Color(0xFF2D5242),
          tertiary: const Color(0xFFD32F2F),
          onSurface: const Color(0xFF0A1F16),
        ),
        scaffoldBackgroundColor: const Color(0xFFF4FBF8),
        appBarTheme: const AppBarTheme(
          backgroundColor: Color(0xFFFFFFFF),
          elevation: 0,
          titleTextStyle: TextStyle(
            color: Color(0xFF0A1F16),
            fontSize: 20,
            fontWeight: FontWeight.w700,
          ),
          iconTheme: IconThemeData(color: Color(0xFF00795A)),
        ),
        navigationBarTheme: NavigationBarThemeData(
          backgroundColor: const Color(0xFFFFFFFF),
          indicatorColor: const Color(0x2200795A),
          labelTextStyle: WidgetStateProperty.all(
            const TextStyle(color: Color(0xFF2D5242), fontSize: 11.5),
          ),
          iconTheme: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.selected)) {
              return const IconThemeData(color: Color(0xFF00795A));
            }
            return const IconThemeData(color: Color(0xFF2D5242));
          }),
        ),
        cardColor: const Color(0xFFFFFFFF),
        dividerColor: const Color(0xFF00795A).withValues(alpha: 0.15),
        textTheme: const TextTheme(
          bodyMedium: TextStyle(color: Color(0xFF2D5242)),
          bodyLarge: TextStyle(color: Color(0xFF0A1F16)),
          titleLarge:
              TextStyle(color: Color(0xFF0A1F16), fontWeight: FontWeight.w700),
        ),
        floatingActionButtonTheme: const FloatingActionButtonThemeData(
          backgroundColor: Color(0xFF00795A),
          foregroundColor: Colors.white,
        ),
        elevatedButtonTheme: ElevatedButtonThemeData(
          style: ElevatedButton.styleFrom(
            backgroundColor: const Color(0xFF00795A),
            foregroundColor: Colors.white,
          ),
        ),
        filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(
            backgroundColor: const Color(0xFF00795A),
            foregroundColor: Colors.white,
          ),
        ),
        chipTheme: ChipThemeData(
          backgroundColor: const Color(0xFFE0F7F0),
          selectedColor: const Color(0xFF00795A).withValues(alpha: 0.15),
          labelStyle: const TextStyle(color: Color(0xFF0A1F16)),
          side: const BorderSide(color: Color(0xFF00795A), width: 0.5),
        ),
        // Ensure dialogs and alerts have proper light mode text
        dialogTheme: const DialogThemeData(backgroundColor: Color(0xFFFFFFFF)),
        listTileTheme: const ListTileThemeData(
          textColor: Color(0xFF0A1F16),
          iconColor: Color(0xFF2D5242),
        ),
        snackBarTheme: const SnackBarThemeData(
          contentTextStyle: TextStyle(color: Color(0xFFFFFFFF)),
        ),
      );
}

// ── App Shell con NavigationBar y Banner global de cocción ───────────────────
class _AppShell extends ConsumerWidget {
  final StatefulNavigationShell navigationShell;
  const _AppShell({required this.navigationShell});

  static const _tabs = [
    (Icons.home_outlined, 'Inicio'),
    (Icons.checkroom_outlined, 'Armario'),
    (Icons.soup_kitchen_outlined, 'Cocina'),
    (Icons.account_balance_wallet_outlined, 'Finanzas'),
    (Icons.restaurant_menu_outlined, 'FoodCoach'),
    (Icons.settings_outlined, 'Ajustes'),
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cookingSession = ref.watch(cookingSessionProvider);
    return Scaffold(
      body: Column(
        children: [
          if (cookingSession != null)
            SafeArea(
              bottom: false,
              child: CookingSessionBanner(session: cookingSession),
            ),
          Expanded(child: navigationShell),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: navigationShell.currentIndex,
        onDestinationSelected: (i) => navigationShell.goBranch(
          i,
          initialLocation: i == navigationShell.currentIndex,
        ),
        destinations: _tabs
            .map((t) => NavigationDestination(icon: Icon(t.$1), label: t.$2))
            .toList(),
      ),
    );
  }
}
