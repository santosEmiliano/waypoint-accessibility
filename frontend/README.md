# Waypoint: frontend

Aplicación Flutter de Waypoint, el sistema de reportes de accesibilidad universitaria. Corre en navegador, iPhone y escritorio (macOS). Consume la API REST del backend.

Responsable: Santos.

## Requisitos

- Flutter con Dart 3.13 o superior (`flutter --version`).
- Para iPhone y macOS: Xcode y una cuenta de Apple para firmar la app.
- Para la versión web: Google Chrome.
- El backend corriendo (ver el README de la raíz), o los datos de ejemplo.

## Cómo ejecutarla

Desde esta carpeta (`frontend/`):

```
flutter pub get
flutter devices           # lista los dispositivos conectados
```

La app usa la API real. Su dirección se especifica con `--dart-define=API_URL=...` y, si no se pone, es `http://localhost:3000`:

| Cliente | Comando |
|---|---|
| Navegador | `flutter run -d chrome --web-port=8080 --dart-define=API_URL=http://localhost:3000` |
| macOS | `flutter run -d macos --dart-define=API_URL=http://localhost:3000` |
| iPhone | `flutter run --release -d <id> --dart-define=API_URL=http://<IP de la computadora>:3000` |

Notas:

- **Navegador:** el puerto `8080` es el que el backend permite por defecto en `CORS_ORIGIN`. Con otro puerto, el navegador bloquea las respuestas.
- **iPhone:** `localhost` es el propio teléfono, así que se usa la IP de la computadora (`ipconfig getifaddr en0`) y los dos deben estar en la misma red. Con una cuenta gratuita de Apple, la app firmada dura **7 días** y hay que instalarla otra vez. La primera vez hay que confiar en el desarrollador en Ajustes → General → VPN y administración de dispositivos.
- **Sin servidor:** con `--dart-define=DATOS_FALSOS=true` la app usa datos de ejemplo en memoria, sin API ni almacenamiento. Las cuentas son `ana@ejemplo.com` / `contrasena123` y `operador@waypoint.local` / `Operador123!`.
- **HTTP y HTTPS:** iOS y macOS solo permiten `http://` hacia la red local (`NSAllowsLocalNetworking`). Hacia internet hace falta HTTPS.

## Compilar

`compilar.sh` compila la web o macOS apuntando a una API:

```
./compilar.sh web https://api.waypoint.lifestyle
./compilar.sh macos https://api.waypoint.lifestyle
```

La dirección queda fija en el build. Cómo publicar la web en el servidor está en [`docs/despliegue-web.md`](../docs/despliegue-web.md). En macOS, la app tiene activo el permiso de red saliente (`com.apple.security.network.client`).

## Pruebas y análisis

```
flutter analyze
flutter test
```

## Estructura de `lib/`

El código se organiza por capas, con responsabilidades separadas:

| Carpeta | Contenido |
|---|---|
| `pantallas/` | Las pantallas de la app: inicio de sesión, principal, listado, detalle, formulario, administración y perfil |
| `componentes/` | Widgets reutilizables que usan varias pantallas |
| `servicios/` | La sesión, el cliente de la API y sus repositorios, el guardado local (sesión, caché y preferencias) y el acceso a cámara, ubicación y acelerómetro |
| `modelos/` | Clases de datos: Reporte, Usuario, Evidencia, Historial |
| `rutas/` | Navegación entre pantallas |
| `tema/` | Colores, tipografía y estilos |
| `utilidades/` | Validadores, formateo de fechas y constantes |

Archivos en la raíz de `lib/`:

- `main.dart`: inicio de la aplicación.
- `aplicacion.dart`: widget raíz `AplicacionWaypoint`, donde se conectan el tema, el tamaño del texto y la sesión.