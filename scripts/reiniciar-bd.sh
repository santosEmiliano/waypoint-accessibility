#!/usr/bin/env bash
# Deja la BD del servidor como recién creada: Las tablas vacías, más lo que crea la seed.
#   ./scripts/reiniciar-bd.sh
#
# Borra TODOS los datos: usuarios, reportes, historial, fotos subidas y sesiones abiertas.
# Después corre la seed (backend/prisma/seed.ts), que crea solo lo necesario para usar la app:
#   - Los roles, las categorías y los estados de los reportes
#   - El operador del .env (SEED_OPERADOR_CORREO y SEED_OPERADOR_CONTRASENA), ningún otro usuario
#
# Para desplegar cambios sin borrar nada está scripts/desplegar.sh.

set -euo pipefail

cd "$(dirname "$0")/.."

COMPOSE=(docker compose -f docker-compose.yml -f docker-compose.prod.yml)

paso() { printf '\n==> %s\n' "$1"; }
fallo() { printf '\nERROR: %s\n' "$1" >&2; exit 1; }

# ----------- REVISIONES -----------
[ -f .env ] || fallo "No existe el .env. Copia .env.example a .env y llena los valores"

# La BD se reinicia desde el contenedor del backend, que tiene Prisma y las migraciones
if [ -z "$("${COMPOSE[@]}" ps --status running -q backend)" ]; then
  fallo "El backend no está corriendo. Levántalo primero con ./scripts/desplegar.sh"
fi

# ----------- CONFIRMACIÓN -----------
cat <<'AVISO'

  Esto BORRA TODOS LOS DATOS de Waypoint en este servidor:
    - Usuarios, reportes, historial y la lista de fotos (tablas vacías)
    - Las fotos subidas (carpeta uploads)
    - Las sesiones abiertas: todos tendrán que volver a iniciar sesión

  Después se corre la seed, que crea:
    - Los roles, las categorías y los estados de los reportes
    - Solo el operador del .env (SEED_OPERADOR_CORREO). Ningún otro usuario

  No se puede deshacer.

AVISO

read -r -p "Escribe BORRAR para continuar: " respuesta
[ "$respuesta" = "BORRAR" ] || fallo "No se borró nada"

# ----------- BD -----------
paso "Borrando la BD y creando las tablas de nuevo"
# --force: sin la pregunta de Prisma, ya se confirmó arriba
"${COMPOSE[@]}" exec -T backend prisma migrate reset --force

# ----------- FOTOS -----------
paso "Borrando las fotos subidas"
"${COMPOSE[@]}" exec -T backend find /app/uploads -mindepth 1 -delete

# ----------- SESIONES -----------
paso "Borrando las sesiones de Redis"
redis_contrasena=$(grep -E '^REDIS_PASSWORD=' .env | cut -d= -f2-)
# REDISCLI_AUTH: La contraseña va como variable y no como argumento, para que no salga en la lista de procesos
"${COMPOSE[@]}" exec -T -e REDISCLI_AUTH="$redis_contrasena" redis redis-cli FLUSHDB

# ----------- SEED -----------
paso "Corriendo la seed: catálogos y el operador"
"${COMPOSE[@]}" exec -T backend prisma db seed

paso "Listo. La BD quedó solo con los catálogos y el operador"
