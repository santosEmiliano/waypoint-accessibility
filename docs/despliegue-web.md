# Despliegue de la web

Cómo se publica la versión web de Waypoint. Flutter compila sus proyectos ej un conjunto de archivos estáticos, así que **se compila en la computadora de quien despliega** y se sube al servidor, donde un servidor web (Caddy) los sirve y, en la misma dirección, manda las peticiones de la API al backend.

```
 Navegador ──► https://waypoint.ejemplo.com
                    │
              ┌─────┴──────── servidor ───────────────────┐
              │  Caddy (80 y 443, certificado automático) │
              │    /auth /reportes /categorias /estados   │
              │    /health /uploads  ──►  backend :3000   │
              │    todo lo demás     ──►  /srv/waypoint-web│
              └───────────────────────────────────────────┘
```

Servir la web y la API desde la **misma dirección** evita problemas de CORS y para el navegador es un solo origen. La web se compila con `API_URL` igual a esa dirección.

## Por qué HTTPS

- La cámara, la ubicación y el acelerómetro del navegador solo funcionan en páginas con HTTPS (excepto `localhost`).
- iOS y macOS bloquean `http://` hacia internet. Solo dejamos pasar la red local (`NSAllowsLocalNetworking`), para probar contra la computadora.

## Qué se necesita

- Un servidor con el backend corriendo (ver `docs/despliegue-bd.md`) y los puertos **80 y 443** abiertos en su firewall.
- Un nombre que apunte a la IP del servidor, con un registro **A**. Si no hay dominio, sirve uno gratis con la IP, por ejemplo, para `203.0.113.5` es `203-0-113-5.sslip.io`, y Caddy le saca el certificado igual.

## 1. Compilar la web

En la computadora de quien hará el deploy, desde `frontend/`:

```bash
./compilar.sh web https://waypoint.ejemplo.com
```

Es lo mismo que `flutter build web --release --dart-define=API_URL=https://waypoint.ejemplo.com`. Deja los archivos en `frontend/build/web/`. La dirección de la API queda fija en el build, si cambia el nombre, hay que compilar de nuevo.

## 2. Subirla al servidor

```bash
ssh root@IP_DEL_SERVIDOR "mkdir -p /srv/waypoint-web"
rsync -avz --delete build/web/ root@IP_DEL_SERVIDOR:/srv/waypoint-web/
```

Para actualizar la web después, se repiten los pasos 1 y 2. No hace falta reiniciar nada.

## 3. Instalar Caddy (una sola vez)

En el servidor (Ubuntu):

```bash
apt install -y debian-keyring debian-archive-keyring apt-transport-https curl
curl -1sLf 'https://dl.cloudsmith.io/public/caddy/stable/gpg.key' | gpg --dearmor -o /usr/share/keyrings/caddy-stable-archive-keyring.gpg
curl -1sLf 'https://dl.cloudsmith.io/public/caddy/stable/debian.deb.txt' | tee /etc/apt/sources.list.d/caddy-stable.list
apt update && apt install -y caddy
```

Editar `/etc/caddy/Caddyfile` y dejar solo esto, con el nombre y el puerto en el que escucha el backend (`PORT` del `.env`):

```
waypoint.ejemplo.com {
    encode zstd gzip

    # La API
    @api path /auth/* /reportes /reportes/* /categorias /estados /health /uploads/*
    handle @api {
        reverse_proxy 127.0.0.1:3000
    }

    # La web
    handle {
        root * /srv/waypoint-web
        try_files {path} /index.html
        file_server
    }
}
```

Y recargar:

```bash
systemctl reload caddy
```

Caddy pide y renueva solo el certificado de HTTPS. Para que lo consiga, el nombre tiene que apuntar ya al servidor y el 80 y el 443 estar abiertos.

## 4. Comprobar

```bash
curl https://waypoint.ejemplo.com/health        # {"estado":"ok"}
```

Abrir `https://waypoint.ejemplo.com` en el navegador, entrar y crear un reporte con foto.

## Los otros clientes

Apuntan a la misma dirección:

- **macOS:** `./compilar.sh macos https://waypoint.ejemplo.com` y abrir `build/macos/Build/Products/Release/waypoint.app`.
- **iPhone:** `flutter run --release -d <id> --dart-define=API_URL=https://waypoint.ejemplo.com`. Con una cuenta gratuita de Apple la app firmada dura **7 días**: hay que instalarla otra vez cuando venza.

## Si la web y la API van en direcciones distintas

Entonces sí hay CORS, y el `.env` del servidor debe llevar en `CORS_ORIGIN` el origen de la web (por ejemplo `https://web.ejemplo.com`, sin diagonal al final), y se reinicia el backend. Varios orígenes se separan con comas.

## Problemas comunes

| Síntoma | Causa |
|---|---|
| Caddy no saca el certificado | El nombre no apunta aún al servidor, o el 80 y el 443 están cerrados |
| La web carga pero no inicia sesión | Se compiló con otra `API_URL`, hay que compilar de nuevo con la dirección correcta |
| Pantalla en blanco | Falta subir `build/web/` completo, o el `try_files` no está en el Caddyfile |
| Las fotos no se ven | Falta `/uploads/*` en el Caddyfile |
