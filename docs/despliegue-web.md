# Despliegue de la web

Cómo se publica la versión web de Waypoint (issues #60 y #74). La web es un conjunto de archivos estáticos: **se compila en la computadora de quien despliega**, se sube al servidor y el mismo Caddy que sirve la API los entrega con HTTPS.

```
 Navegador ──► https://waypoint.lifestyle                 (la web)
      │                  │
      │         ┌────────┴──────── droplet ──────────────────────────┐
      │         │  Caddy (80 y 443, certificado automático)          │
      │         │    waypoint.lifestyle      ──► /srv/waypoint-web   │
      └────────►│    api.waypoint.lifestyle  ──► backend :3000       │
 https://api.   └────────────────────────────────────────────────────┘
 waypoint.lifestyle
```

La web y la API tienen **nombres distintos**, así que para el navegador son orígenes distintos y la API tiene que dar permiso (CORS). Por eso:

- La web se compila con `API_URL=https://api.waypoint.lifestyle`, la dirección de la **API**.
- El `.env` del servidor lleva `CORS_ORIGIN=https://waypoint.lifestyle`.

El servidor, Caddy y el backend se explican en [`despliegue-backend.md`](despliegue-backend.md). Esta guía cubre solo la web.

## Por qué HTTPS

- La cámara, la ubicación y el acelerómetro del navegador solo funcionan en páginas con HTTPS (excepto `localhost`).
- iOS y macOS bloquean `http://` hacia internet. Solo dejamos pasar la red local (`NSAllowsLocalNetworking`), para probar contra la computadora.

## Qué tiene que estar listo

- Los registros de DNS en Hostinger: un `A` de `api` y un `A` de `@` que apunten a la IP del droplet, y el `CNAME` de `www`.
- El backend desplegado, con `https://api.waypoint.lifestyle/health` respondiendo `{"estado":"ok"}`.
- El bloque de la web activo en `caddy/Caddyfile` y la carpeta `/srv/waypoint-web` montada en Caddy (rama `setup/despliegue-final`), ya desplegado con `scripts/desplegar.sh`.
- `CORS_ORIGIN=https://waypoint.lifestyle` en el `.env` del servidor. Sin esto el navegador carga la web pero bloquea todas las respuestas de la API.

## 1. Compilar la web

En tu computadora, desde `frontend/`:

```bash
./compilar.sh web https://api.waypoint.lifestyle
```

Es lo mismo que `flutter build web --release --dart-define=API_URL=https://api.waypoint.lifestyle`. Deja los archivos en `frontend/build/web/`. La dirección de la API queda fija en el build: si cambia el dominio, hay que compilar de nuevo.

## 2. Subirla al servidor

```bash
ssh root@IP_DEL_SERVIDOR "mkdir -p /srv/waypoint-web"
rsync -avz --delete build/web/ root@IP_DEL_SERVIDOR:/srv/waypoint-web/
```

Si tu llave SSH no es la de siempre, agrega `-e "ssh -i ~/.ssh/tu_llave"` al `rsync`. Para actualizar la web después, se repiten los pasos 1 y 2. **No hace falta desplegar ni reiniciar nada**: Caddy lee la carpeta directamente.

## 3. Comprobar

```bash
curl -sI https://waypoint.lifestyle | head -1          # HTTP/2 200
curl -sI https://www.waypoint.lifestyle | grep -i location   # https://waypoint.lifestyle/
```

Abre `https://waypoint.lifestyle` en el navegador, entra, y recorre Inicio y un reporte. Con las herramientas del navegador (F12, pestaña Red) no debe haber errores de CORS. Prueba también crear un reporte con foto: la cámara y la ubicación piden permiso del navegador.

## Los otros clientes

Apuntan a la misma API, sin pasar por la web:

- **macOS:** `./compilar.sh macos https://api.waypoint.lifestyle` y abrir `build/macos/Build/Products/Release/waypoint.app`.
- **iPhone:** `flutter run --release -d <id> --dart-define=API_URL=https://api.waypoint.lifestyle`. Con una cuenta gratuita de Apple la app firmada dura **7 días**: hay que instalarla otra vez cuando venza.

## Problemas comunes

| Síntoma | Causa |
|---|---|
| La web carga pero no inicia sesión, y la consola dice `blocked by CORS policy` | `CORS_ORIGIN` está vacío o no es exactamente `https://waypoint.lifestyle` (con `https`, sin diagonal al final). Se corrige en el `.env` del servidor y se corre `scripts/desplegar.sh` |
| La web carga pero no inicia sesión, y no hay error de CORS | Se compiló con otra `API_URL`; compilar de nuevo con `https://api.waypoint.lifestyle` |
| Pantalla en blanco | Falta subir `build/web/` completo, o `/srv/waypoint-web` está vacía |
| Después de actualizar sigue la versión vieja | El navegador guardó la anterior. Recargar sin caché (Cmd+Shift+R) o abrir en una ventana privada |
| `https://waypoint.lifestyle` no conecta | Caddy todavía no saca el certificado (tarda unos segundos la primera vez), el DNS de `@` no apunta al servidor, o el bloque de la web no está activo en el `Caddyfile` |
| Las fotos no se ven | Revisar el CORS de la API y que `/uploads` responda en `https://api.waypoint.lifestyle` |
