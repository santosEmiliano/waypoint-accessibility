# Despliegue de la BD

Cómo se pone la BD (MySQL y Redis) en la nube (issue #44). Va en un **droplet de DigitalOcean de 6 USD al mes**, el mismo servidor donde corre el backend (#47, ver `docs/despliegue-backend.md`). Se eligió así porque el proyecto dura alrededor de un mes: se cobra por segundo y al final se borra el droplet.

- **Persistencia:** los datos viven en volúmenes de Docker, así que no se pierden al reiniciar los contenedores ni el servidor.
- **Credenciales:** solo están en el `.env` del servidor, nunca en el repo.
- **Sin acceso desde internet:** MySQL y Redis escuchan solo en `127.0.0.1` del servidor. El backend llega a ellos por la red interna de Docker y el equipo entra con un túnel SSH.

```
 Internet ──► 22 (SSH), 80 y 443 ──► caddy ──► backend ──► mysql (3306)
                                                       ──► redis (6379)
          ┌──────────────────────── droplet ─────────────────────────┐
          │  Todo en Docker. Solo caddy publica puertos a internet.  │
          │  MySQL y Redis publican solo en 127.0.0.1 (túnel SSH)    │
          └──────────────────────────────────────────────────────────┘
```

## Archivos

| Archivo | Para qué |
|---|---|
| `docker-compose.yml` | El mismo de desarrollo: MySQL 8.4 y Redis, con los puertos solo en `127.0.0.1` y volúmenes |
| `docker-compose.prod.yml` | Lo del servidor, encima del anterior: `restart: always`, MySQL con menos memoria para que quepa en 1 GB, y los servicios `backend` y `caddy` |
| `scripts/desplegar.sh` | Trae lo último de `main` y levanta todo. El backend aplica las migraciones al arrancar |
| `scripts/reiniciar-bd.sh` | Deja la BD vacía con la semilla. **Borra todos los datos y las fotos** |
| `.env` del servidor | Contraseñas de producción. Se crea a mano en el servidor; no se sube |

Con los ajustes, MySQL usa unos 220 MB, Redis unos 4 MB, el backend unos 100 MB y Caddy unos 14 MB.

## 1. Crear el droplet

En DigitalOcean: **Create → Droplets**.

| Opción | Valor |
|---|---|
| Región | San Francisco o Nueva York (las más cercanas a México) |
| Imagen | Ubuntu 24.04 LTS |
| Tamaño | Basic → Regular → **6 USD/mes** (1 GB de RAM, 1 CPU, 25 GB) |
| Autenticación | **SSH Key** (no contraseña). Si no tienes una: `ssh-keygen -t ed25519` y pega el contenido de `~/.ssh/id_ed25519.pub` |
| Backups | No (cuestan extra; para un mes basta el respaldo manual del paso 7) |

Después, en **Networking → Firewalls**, crea el firewall (`waypoint-firewall`) con estas reglas de entrada y aplícalo al droplet. Las de salida se dejan como vienen:

| Regla | Para qué |
|---|---|
| SSH (22) | Entrar al servidor |
| HTTP (80) y HTTPS (443) | Caddy: el backend y la web con HTTPS |
| ICMP | Que el servidor responda al `ping`, para revisar si está arriba |

**No abras el 3306 ni el 6379.** Se comprobó desde fuera: el 3306, el 6379 y el 3000 no responden.

## 2. Preparar el servidor

Desde tu computadora:

```bash
ssh root@IP_DEL_DROPLET
```

Ya en el servidor:

```bash
# Actualizar e instalar Docker
apt update && apt upgrade -y
curl -fsSL https://get.docker.com | sh

# 1 GB de swap: con MySQL, Redis y el backend en 1 GB de RAM, evita que el sistema mate un proceso
fallocate -l 1G /swapfile && chmod 600 /swapfile && mkswap /swapfile && swapon /swapfile
echo '/swapfile none swap sw 0 0' >> /etc/fstab

# El código
git clone https://github.com/santosEmiliano/waypoint-accessibility.git /opt/waypoint
cd /opt/waypoint
```

## 3. El `.env` del servidor

Es uno solo, `/opt/waypoint/.env`, y lo usan Docker (MySQL y Redis) y el backend. Como empieza con punto, `ls` no lo muestra: se ve con `ls -a`.

```bash
cp .env.example .env
chmod 600 .env     # solo root lo puede leer
nano .env
```

Qué cambiar respecto al de desarrollo:

| Variable | Valor en el servidor |
|---|---|
| `NODE_ENV` | `production` |
| `DB_PASSWORD`, `DB_ROOT_PASSWORD`, `REDIS_PASSWORD`, `JWT_SECRET` | Nuevas y largas. Genera cada una con `openssl rand -hex 24` (solo letras y números: el compose las mete dentro de una URL). **Nunca** las de desarrollo. `JWT_SECRET` debe tener al menos 32 caracteres |
| `DATABASE_URL` y `REDIS_URL` | Con las contraseñas nuevas y `127.0.0.1`. Son para el túnel SSH: el backend recibe las suyas del compose (paso 6) |
| `SHADOW_DATABASE_URL` | Se borra: solo sirve para crear migraciones en desarrollo |
| `SEED_OPERADOR_CORREO` y `SEED_OPERADOR_CONTRASENA` | El operador real de la demo, con una contraseña fuerte |
| `RESEND_API_KEY` | La llave para mandar el código de verificación del correo. Sin ella, el registro responde `503` (ver `docs/correo.md`) |

Las contraseñas se pasan al equipo por privado, nunca por el repo ni por el chat del grupo.

**Ojo con las contraseñas de MySQL:** MySQL solo las lee la primera vez, cuando crea su volumen. Si después se cambia `DB_PASSWORD` en el `.env`, la contraseña real en MySQL sigue siendo la anterior y el backend ya no se conecta. Para cambiarla hay que hacerlo en los dos lados (con `ALTER USER` en MySQL y en el `.env`).

## 4. Levantar todo

```bash
cd /opt/waypoint
./scripts/desplegar.sh
```

El script levanta MySQL, Redis, el backend y Caddy, y espera a que estén sanos. **Las migraciones las aplica el backend al arrancar** (`prisma migrate deploy` en su contenedor), así que cada migración nueva que se mergea a `main` se aplica con el siguiente despliegue. El servidor no necesita Node instalado: todo corre dentro del contenedor.

## 5. Migraciones y semilla

Las migraciones ya quedaron aplicadas en el paso 4. La semilla se corre una vez, la primera vez, desde el contenedor del backend:

```bash
docker compose -f docker-compose.yml -f docker-compose.prod.yml exec backend prisma db seed
```

Es idempotente: si se corre de nuevo no duplica nada ni le cambia la contraseña al operador.

Antes del backend, las migraciones y la semilla se corrían desde una computadora por un túnel SSH. Ya no hace falta; el túnel queda solo para ver la BD con Workbench (paso 7).

## 6. Cómo se conecta el backend

El backend corre en un contenedor del mismo `docker compose`. `docker-compose.prod.yml` le arma sus propias `DATABASE_URL` y `REDIS_URL` con los nombres de los servicios (`mysql` y `redis`), así que las del `.env` se quedan con `127.0.0.1` para el túnel SSH. El backend solo recibe las variables que usa: no recibe la contraseña de root de MySQL.

`mysql` es el nombre del servicio en la red interna de Docker. `backend/src/db/prisma.ts` lo trata igual que `127.0.0.1` porque la contraseña no sale del servidor. Contra cualquier otro host exige TLS.

## 7. Comprobar y respaldar

**Que los datos sobreviven a un reinicio** (criterio de #44, prueba 9.2):

```bash
docker compose exec mysql sh -c 'mysql -uroot -p"$MYSQL_ROOT_PASSWORD" waypoint -e "SELECT COUNT(*) FROM categorias"'
reboot
# Espera un minuto, vuelve a entrar por SSH y repite el SELECT: debe dar lo mismo.
```

Los contenedores tienen `restart: always`, así que vuelven solos después del reinicio.

**Respaldo manual** (antes de algo riesgoso y antes de borrar el droplet). La BD y las fotos se respaldan por separado, porque las fotos no están en la BD sino en el volumen `uploads_datos`:

```bash
cd /opt/waypoint
docker compose exec -T mysql sh -c 'mysqldump -uroot -p"$MYSQL_ROOT_PASSWORD" --single-transaction waypoint' > respaldo.sql
docker cp waypoint-backend-1:/app/uploads ./respaldo-uploads
```

Y desde tu computadora, para bajarlos: `scp -r root@IP_DEL_DROPLET:/opt/waypoint/respaldo.sql root@IP_DEL_DROPLET:/opt/waypoint/respaldo-uploads .`

**Entrar a la BD con Workbench:** abre un túnel en una terminal y déjala abierta. Tu puerto 3307 queda conectado al 3306 del servidor:

```bash
ssh -N -L 3307:127.0.0.1:3306 root@IP_DEL_DROPLET
```

En Workbench conéctate a `127.0.0.1`, puerto `3307`, con el usuario de `DB_USER`.

## 8. Reiniciar la BD y los datos de la presentación

`./scripts/reiniciar-bd.sh` (ver `docs/despliegue-backend.md`) borra los usuarios, los reportes, el historial, **las fotos de `uploads`** y las sesiones, y vuelve a correr la semilla. Pide escribir `BORRAR`.

Los datos de la presentación (5 cuentas con 14 reportes y sus fotos) **no están en el repo**, porque son cuentas que se usan en el servidor. Viven en el servidor, en `/root/fotos-registros`, fuera de Docker: las fotos con el nombre que les pondría el backend (`<uuid>.jpg`) y el script `demo-registros.ts`, que crea las cuentas y los reportes con las mismas funciones de `backend/src/db` que usa la API. Si alguna cuenta ya existe o falta una foto, se detiene sin crear nada.

Para dejar el servidor como en la presentación, en este orden (si se copian las fotos antes de reiniciar, el reinicio las borra):

```bash
cd /opt/waypoint
./scripts/reiniciar-bd.sh
docker cp /root/fotos-registros/. waypoint-backend-1:/app/uploads/
docker exec -u root waypoint-backend-1 sh -c "chown node:node /app/uploads/*.jpg; mv /app/uploads/demo-registros.ts /app/"
docker exec waypoint-backend-1 node --import tsx demo-registros.ts
```

La contraseña de las cuentas de la presentación se pasa por privado.

## Ojo

- `docker compose down -v` **borra los datos**: la BD, las sesiones, las fotos y los certificados (los volúmenes). Para detener sin borrar: `docker compose -f docker-compose.yml -f docker-compose.prod.yml down`.
- Un droplet apagado **se sigue cobrando**. Al terminar el proyecto: respaldo, y luego **Destroy** en DigitalOcean.
- Docker se salta el firewall de Ubuntu (`ufw`) en los puertos que publica. Por eso MySQL y Redis van en `127.0.0.1`, `ufw` se deja apagado y el firewall que cuenta es el de DigitalOcean.
