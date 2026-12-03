#!/usr/bin/env bash
# Despliega Waypoint en el servidor con lo último de main.
# Se corre cada vez que se mergea algo, y también la primera vez
#   ./scripts/desplegar.sh
#
# No borra datos: La BD, las fotos, las sesiones y los certificados viven en volúmenes de Docker,
# que se quedan aunque se reconstruyan los contenedores. Para empezar con la BD vacía está
# scripts/reiniciar-bd.sh. Pasos completos en docs/despliegue-backend.md.

# Se detiene en el primer error, en vez de seguir con algo a medias
set -euo pipefail

# Siempre desde la raíz del repo, aunque se llame desde otra carpeta
cd "$(dirname "$0")/.."

COMPOSE=(docker compose -f docker-compose.yml -f docker-compose.prod.yml)
# Último commit que se desplegó bien. Va dentro de .git para que git no lo vea como archivo nuevo
ULTIMO_DESPLIEGUE=.git/waypoint-ultimo-despliegue

paso() { printf '\n==> %s\n' "$1"; }
fallo() { printf '\nERROR: %s\n' "$1" >&2; exit 1; }

# ----------- REVISIONES -----------
paso "Revisando el repo"

[ -f .env ] || fallo "No existe el .env. Copia .env.example a .env y llena los valores"

rama=$(git rev-parse --abbrev-ref HEAD)
[ "$rama" = "main" ] || fallo "El servidor está en la rama $rama. Regrésalo con: git switch main"

# Un archivo del repo editado a mano en el servidor haría fallar el pull o se perdería
if [ -n "$(git status --porcelain --untracked-files=no)" ]; then
  git status --short --untracked-files=no
  fallo "Hay archivos del repo modificados en el servidor. Los cambios van por PR, no aquí"
fi

# ----------- CÓDIGO -----------
paso "Trayendo lo último de main"

antes=$(git rev-parse HEAD)
# --ff-only: Si el servidor tuviera commits propios, falla en vez de mezclar
git pull --ff-only
despues=$(git rev-parse HEAD)

if [ "$antes" = "$despues" ]; then
  echo "No hay cambios nuevos. Se revisa que todo siga levantado"
else
  echo "Cambios nuevos:"
  git log --oneline "$antes..$despues"
fi

# ----------- BD Y BACKEND -----------
paso "Levantando MySQL, Redis, el backend y Caddy"

# Cada build da una imagen nueva aunque el código sea el mismo, y eso reinicia el backend
# (unos segundos sin API). Por eso solo se construye si cambió backend/ desde el último despliegue
# que salió bien, o si no hay registro (primera vez, o el anterior falló a medias)
construir=()
ultimo=$(cat "$ULTIMO_DESPLIEGUE" 2>/dev/null || true)
if [ -z "$ultimo" ] || ! git diff --quiet "$ultimo" HEAD -- backend; then
  echo "Cambió el backend: se construye de nuevo"
  construir=(--build)
fi

# Las migraciones nuevas las aplica el backend al arrancar.
# --wait espera a que todos respondan su healthcheck
if ! "${COMPOSE[@]}" up -d "${construir[@]}" --remove-orphans --wait --wait-timeout 180; then
  echo "Últimos logs del backend:"
  "${COMPOSE[@]}" logs --tail 30 backend
  fallo "Algún servicio no arrancó"
fi

# Caddy no se reinicia si solo cambió el Caddyfile: Se le pide que lo vuelva a leer, sin cortar conexiones
"${COMPOSE[@]}" exec -T caddy caddy reload --config /etc/caddy/Caddyfile

# ----------- WEB (SANTOS) -----------
# La web no se construye aquí: se compila en una computadora y se sube a /srv/waypoint-web, que
# Caddy sirve en https://waypoint.lifestyle (docs/despliegue-web.md). No hace falta desplegar para
# actualizarla.

# ----------- REVISIÓN FINAL -----------
dominio=$(grep -E '^API_DOMINIO=' .env | cut -d= -f2- || true)
dominio=${dominio:-api.waypoint.lifestyle}
paso "Probando https://$dominio/health"

# La primera vez Caddy tarda unos segundos en sacar el certificado: se reintenta hasta 1 minuto
for intento in $(seq 1 12); do
  if curl -fsS --max-time 5 "https://$dominio/health"; then
    echo
    break
  fi
  [ "$intento" -eq 12 ] && fallo "No responde https://$dominio/health. Revisa: ${COMPOSE[*]} logs caddy"
  sleep 5
done

# Solo se guarda si todo salió bien
git rev-parse HEAD > "$ULTIMO_DESPLIEGUE"

# ----------- LIMPIEZA -----------
paso "Borrando las imágenes viejas del backend"
# Cada build deja la imagen anterior sin nombre: sin esto el disco se va llenando
docker image prune -f

paso "Listo"
"${COMPOSE[@]}" ps
