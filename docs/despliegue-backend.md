# Despliegue del backend

Cómo se pone el backend en internet con HTTPS (issue #47). Queda en **https://api.waypoint.lifestyle**, en el mismo droplet que la BD (ver `docs/despliegue-bd.md`).

- **HTTPS automático:** Caddy saca y renueva el certificado de Let's Encrypt. Lo que llega por `http://` lo manda a `https://`.
- **El backend no queda abierto a internet:** solo Caddy le llega, por la red interna de Docker.
- **Se despliega con un comando:** `./scripts/desplegar.sh` trae lo último de `main` y levanta todo. No borra datos.

```
 Internet ──► 80 y 443 ──► caddy ──► backend:3000 ──► mysql:3306
                                                  ──► redis:6379
          ┌──────────────────── droplet ─────────────────────┐
          │  Todo en Docker. Solo caddy publica puertos      │
          │  (MySQL y Redis siguen solo en 127.0.0.1)        │
          └──────────────────────────────────────────────────┘
```

## Archivos

| Archivo | Para qué |
|---|---|
| `backend/Dockerfile` | La imagen del backend: Node 22, el cliente de Prisma y las migraciones al arrancar. Corre sin root |
| `docker-compose.prod.yml` | Agrega los servicios `backend` y `caddy` encima de MySQL y Redis |
| `caddy/Caddyfile` | Los dominios (la API y la web), el HTTPS y el tope de 6 MB por petición |
| `scripts/desplegar.sh` | Trae lo último de `main` y levanta todo. Se corre en cada despliegue |
| `scripts/reiniciar-bd.sh` | Deja la BD vacía con los catálogos y el operador. **Borra todos los datos** |

Medido en una prueba: el backend usa unos 100 MB de RAM, Caddy unos 14 MB, MySQL unos 220 MB y Redis unos 4 MB. Cabe en el droplet de 1 GB con el swap del paso 2 de `despliegue-bd.md`.

## 1. Primera vez

Lo de `despliegue-bd.md` ya tiene que estar hecho: el droplet, Docker, el swap, el repo en `/opt/waypoint` y el `.env`.

**El dominio.** En Hostinger hay un registro `A` de `api` que apunta a la IP del droplet. Para revisar que ya resuelve, desde cualquier computadora:

```bash
nslookup api.waypoint.lifestyle 8.8.8.8
```

Debe responder la IP del droplet. Si no, Caddy no puede sacar el certificado.

**El firewall** de DigitalOcean deja pasar el 22, el 80 y el 443 (paso 1 de `despliegue-bd.md`).

**El `.env` del servidor.** Además de lo de `despliegue-bd.md`:

| Variable | Valor en el servidor |
|---|---|
| `NODE_ENV` | `production` |
| `JWT_SECRET` | **Al menos 32 caracteres.** Con menos, el backend arranca pero falla al iniciar sesión o registrarse |
| `SEED_OPERADOR_CORREO` y `SEED_OPERADOR_CONTRASENA` | El operador real. Los usa `reiniciar-bd.sh` |
| `CORS_ORIGIN` | `https://waypoint.lifestyle`, el origen de la web. La app del celular no lo necesita. Si queda vacío, el navegador bloquea las respuestas de la API |
| `RESEND_API_KEY` | La llave de Resend para mandar el código de verificación del correo. **Obligatoria**: sin ella, el registro responde `503`. Cómo se crea y dónde nunca debe ir: `docs/correo.md` |
| `CORREO_REMITENTE` | No hace falta: por defecto es `Waypoint <no-responder@waypoint.lifestyle>` |
| `DATABASE_URL` y `REDIS_URL` | **No se cambian.** El compose arma las del backend con `mysql` y `redis`; las del `.env` se quedan con `127.0.0.1` para el túnel SSH |

Para revisar el largo de `JWT_SECRET` sin que se vea en pantalla:

```bash
cd /opt/waypoint
awk -F= '/^JWT_SECRET=/ { print length($2) }' .env
```

**Desplegar.** La primera vez hace falta un `git pull` a mano, porque el script todavía no está en el servidor:

```bash
cd /opt/waypoint
git pull
./scripts/desplegar.sh
```

La primera vez tarda unos minutos: construye la imagen del backend y Caddy saca el certificado. Al final debe salir `{"estado":"ok"}` y la lista de los 4 servicios.

**Probar** desde el celular, con datos móviles y no el wifi: abre https://api.waypoint.lifestyle/health en el navegador. Debe salir `{"estado":"ok"}` con el candado del HTTPS.

## 2. Cada vez que se mergea algo

```bash
cd /opt/waypoint
./scripts/desplegar.sh
```

Qué hace:

1. Revisa que exista el `.env`, que el servidor esté en `main` y que nadie haya editado archivos del repo en el servidor.
2. Trae lo último de `main` y muestra los commits nuevos.
3. Levanta MySQL, Redis, el backend y Caddy, y espera a que estén sanos. **Solo reconstruye el backend si cambió algo en `backend/`**, porque reconstruirlo lo reinicia y deja unos segundos sin API.
4. El backend aplica las migraciones nuevas al arrancar. Ya no hace falta correrlas por el túnel.
5. Le pide a Caddy que vuelva a leer el `Caddyfile`, sin cortar conexiones.
6. Prueba `https://api.waypoint.lifestyle/health` y borra las imágenes viejas para que no se llene el disco.

Si algo falla, se detiene y dice qué pasó. Si el backend no arranca, muestra sus últimos logs.

**No borra nada.** La BD, las fotos, las sesiones y los certificados viven en volúmenes de Docker, que se quedan aunque se reconstruyan los contenedores:

| Volumen | Qué guarda |
|---|---|
| `mysql_datos` | La BD |
| `redis_datos` | Las sesiones |
| `uploads_datos` | Las fotos subidas |
| `caddy_datos` | Los certificados |

## 3. Reiniciar la BD

Para empezar de cero, por ejemplo antes de la demo:

```bash
cd /opt/waypoint
./scripts/reiniciar-bd.sh
```

Pide escribir `BORRAR` y después:

1. Borra la BD y vuelve a crear las tablas.
2. Borra las fotos subidas.
3. Borra las sesiones: todos tienen que volver a iniciar sesión.
4. Corre la seed, que crea los roles, las categorías, los estados y **solo el operador del `.env`**. Ningún otro usuario.

**No se puede deshacer.** Si hay algo que guardar, primero saca el respaldo del paso 7 de `despliegue-bd.md`.

## 4. Revisar qué pasa

Los comandos de Docker necesitan los dos archivos del compose:

```bash
cd /opt/waypoint
docker compose -f docker-compose.yml -f docker-compose.prod.yml ps
```

```bash
docker compose -f docker-compose.yml -f docker-compose.prod.yml logs -f backend
```

```bash
docker compose -f docker-compose.yml -f docker-compose.prod.yml logs -f caddy
```

`ps` debe mostrar los 4 servicios arriba, y MySQL, Redis y el backend con `(healthy)`. En `logs`, `Ctrl+C` sale sin detener nada. Los logs del backend y de Caddy guardan hasta 30 MB cada uno y después se borran los más viejos.

## 5. Web

La web (los archivos que genera `flutter build web`) se sirve en `https://waypoint.lifestyle` con el mismo Caddy. Se **compila en la computadora**, no en el servidor, y se sube a `/srv/waypoint-web`, la carpeta que Caddy lee (`docker-compose.prod.yml` la monta en `/srv/web`). Para actualizar la web no hace falta desplegar: se sube la carpeta y ya.

La guía completa está en [`despliegue-web.md`](despliegue-web.md). Lo que hay que tener en el servidor:

1. **Hostinger:** un registro `A` de `@` que apunte a la IP del droplet, y el `CNAME` de `www`. Ya están.
2. **El `.env` del servidor:** `CORS_ORIGIN=https://waypoint.lifestyle`, para que el backend acepte las peticiones de la web.
3. **Desplegar:** `./scripts/desplegar.sh`. Recrea el backend con el `CORS_ORIGIN` nuevo, monta la carpeta de la web en Caddy y le pide que lea el `Caddyfile` nuevo. Caddy saca el certificado de `waypoint.lifestyle` la primera vez, y `www.waypoint.lifestyle` redirige al dominio sin `www`.

## Ojo

- **No borres el volumen `caddy_datos`.** Si se pierden los certificados, Caddy los pide de nuevo, y Let's Encrypt limita cuántos da por semana al mismo dominio.
- `docker compose down -v` **borra todos los datos**. Para detener sin borrar: `docker compose -f docker-compose.yml -f docker-compose.prod.yml down`.
- Los cambios se hacen por PR y se despliegan con el script. Si se edita un archivo del repo en el servidor, el script se detiene. Para descartar el cambio: `git restore <archivo>`.
- La imagen del backend pesa alrededor de 1 GB, porque lleva las dependencias de desarrollo: el servidor corre con `tsx` y migra con el CLI de Prisma.
