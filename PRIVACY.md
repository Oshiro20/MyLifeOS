# Política de Privacidad — MyLifeOS (Beta Cerrada)

Última actualización: 2026

## 1. Datos que se guardan en tu dispositivo
MyLifeOS funciona de manera *offline-first* para tus registros diarios (despensa, recetas, plan semanal, armario, comidas y preferencias) en una base de datos local SQLite (`mylifeos.sqlite`) y en almacenamiento local de tu dispositivo.

## 2. Qué datos salen de tu dispositivo (solo cuando usas funciones conectadas)
- **Cuenta del Ecosistema y Respaldo en la Nube (opcional):** usuario, nombre visible, correo opcional, contraseña con hash seguro y tu archivo de respaldo (sin fotos por defecto). **Importante:** durante la beta cerrada, el respaldo en la nube **no cuenta con cifrado de extremo a extremo (E2E)**.
- **Funciones con IA (opcional, requiere sesión):** los textos e imágenes que envíes a consultas de IA (asistente, evaluación de comidas, sugerencias, importación de recetas, escáner corporal) pasan por nuestro proxy autenticado en Render hacia proveedores de IA externos (Gemini, Cloudflare Workers AI, Mistral, OpenRouter).
- **Escáner corporal (opcional):** requiere tu consentimiento explícito en pantalla; la foto temporal se elimina de tu dispositivo apenas concluye el análisis y se excluye de los respaldos.
- **Clima, actualizaciones y notificaciones:** consulta de clima por ciudad (Open-Meteo), verificación de nuevas versiones (GitHub Releases) y avisos push de actualización (Firebase Cloud Messaging).

## 3. Aviso sobre salud, nutrición y finanzas
Las estimaciones de calorías, macros, porcentaje de grasa corporal, sugerencias de menú o análisis financieros generados por IA son **estrictamente orientativos** y no constituyen consejo médico, nutricional ni financiero profesional.

## 4. Tus derechos y eliminación de datos (Ley 29733 — Perú)
- Puedes borrar todos tus datos locales (base de datos, preferencias, fotos y cachés) desde **Ajustes → Zona de Peligro → Borrar todos los datos**.
- Puedes eliminar permanentemente tu cuenta del ecosistema y todos los datos asociados en la nube desde **Ajustes → Gestionar cuenta → Eliminar cuenta de la nube**.
