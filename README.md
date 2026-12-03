# MyLifeOS

> [!IMPORTANT]
> **Estado del Proyecto**: 🟢 PRODUCCIÓN ACTIVA
> **Versión Actual**: v3.14.1
> **Repositorio**: `Oshiro20/MyLifeOS`

MyLifeOS es un aplicativo personal estructurado con **Clean Architecture** y arquitectura **Multi-Package**. Sigue un modelo **Offline-First** gestionado con Drift (SQLite), garantizando que las funcionalidades críticas operen sin depender de conexión a internet.

## ✨ Características Principales (Módulos)

- **Armario:** Gestión de prendas, outfits, y análisis de color vía extracción de imágenes.
- **Cocina / Despensa inteligente:** Inventario de ingredientes con fechas de vencimiento, recetas de rescate estructuradas desde Despensa, filtros en Recetas, cocción de menú completo y **sesión de cocción persistente** con banner global.
- **Food Coach:** Registro diario y semanal categorizado (💚 Saludable, 💛 Balanceado, 🔴 Chatarra) e importador de recetas.
- **Notificaciones inteligentes:** Acciones rápidas en segundo plano (sin abrir la app), arranque en frío enrutado, recordatorios proactivos y **horas silenciosas**.
- **Integración con WalletAI:** Puente de ecosistema local con **WalletAI** y detección automática de actualizaciones.
- **Actualizaciones OTA + FCM:** Chequeo periódico en segundo plano cada 2 h (WorkManager) con validación de APK, notificación push instantánea vía **Firebase Cloud Messaging (FCM)** y limpieza de tareas fantasma en Recientes de Android.
- **Media y Respaldo:** Gestión local de assets (fotos) y exportación/importación manual cifrada.

## 🏗️ Estructura del Repositorio (Clean Architecture)

```text
Aplicativo_Personal/
├── apps/
│   └── mobile/           # Entry point Android/Desktop (Riverpod, Theme, GoRouter, FCM)
├── packages/
│   ├── core/             # Utilidades, OTA/FCM, notificaciones, IA, backups y sesión de cocina
│   ├── domain/           # Entidades limpias y puertos (IRepositories)
│   ├── data/             # Implementación Offline-First con Drift DB
│   └── features/         # Módulos aislados (armario, cocina, media, settings, etc.)
├── scripts/              # Scripts de mantenimiento y fuentes de recetas
└── docs/                 # Bitácora, ADRs, Mapa de Arquitectura e historial de releases
```

## 🔐 Configuración y Seguridad

Las credenciales nunca se suben al repositorio (bloqueadas en `.gitignore`):
- Raíz `.env` (ver `.env.example` como plantilla: `GEMINI_API_KEY`, `TIKTOK_API_KEY`, `SUPABASE_URL`, `SUPABASE_ANON_KEY`).
- `apps/mobile/android/app/google-services.json` (Firebase / FCM, local únicamente).
- `apps/mobile/android/key.properties` y `*.jks` (firma Android, local únicamente).

## 🚀 Requerimientos y Setup

1. **Flutter SDK:** `>=3.10.0`
2. **Dart SDK:** `>=3.10.0`

```bash
# Instalar dependencias de la app principal
cd apps/mobile
flutter pub get

# Generar esquemas de base de datos (Drift)
cd ../../packages/data
dart run build_runner build --delete-conflicting-outputs

# Compilar APK release Android
cd ../../apps/mobile
flutter build apk --release
```

## 📚 Documentación Técnica

- **[Mapa de Arquitectura](docs/ARCHITECTURE_MAP.md):** Detalle del flujo de dependencias.
- **[Bitácora de Progreso](docs/PROGRESS.md):** Checklist y log de cambios.
- **[ADRs (Architecture Decision Records)](docs/ADRs/):** Registro de decisiones tecnológicas.
- **[Historial de Releases](docs/releases/):** Documentación histórica de versiones y cambios.

## 🧭 Principios de Contribución

- Mantener la separación estricta: `UI -> Providers -> UseCases -> Repositories -> Data sources`.
- Confirmar cambios con Conventional Commits atómicos y nunca subir archivos `.env*`, binarios `.apk` ni credenciales.
