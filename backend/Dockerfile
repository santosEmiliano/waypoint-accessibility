# Imagen del backend de Waypoint para el servidor.
# Se construye desde docker-compose.prod.yml, que le pasa las variables del .env.

# Debian slim y no Alpine: Prisma descarga su motor de migraciones para Debian sin problemas
FROM node:22-bookworm-slim

# Prisma necesita OpenSSL para detectar la plataforma y correr las migraciones
RUN apt-get update \
  && apt-get install -y --no-install-recommends openssl \
  && rm -rf /var/lib/apt/lists/*

WORKDIR /app

# Primero solo las dependencias, para que Docker las reuse si solo cambia el código
COPY package.json package-lock.json ./
# Se instalan también las de desarrollo: el servidor corre con tsx y migra con el CLI de Prisma
RUN npm ci && npm cache clean --force

COPY . .

# El cliente de Prisma no se sube al repo, se genera aquí.
# prisma7.config.ts pide DATABASE_URL aunque generate no se conecta, por eso va una de relleno
RUN DATABASE_URL="mysql://relleno:relleno@localhost:3306/relleno" npx prisma generate

# La carpeta de fotos se crea con dueño node, para que el volumen nazca con ese dueño
RUN mkdir -p uploads && chown node:node uploads

# Sin root: si alguien rompe el servidor, no tiene permisos sobre el contenedor
USER node

ENV NODE_ENV=production
# Para llamar prisma y tsx directo, como hace npm run. La seed (prisma db seed) corre "tsx prisma/seed.ts"
# y sin esto no encuentra tsx
ENV PATH=/app/node_modules/.bin:$PATH
EXPOSE 3000

# Docker revisa /health cada 30 s y marca el contenedor como unhealthy si no responde
HEALTHCHECK --interval=30s --timeout=5s --start-period=30s --retries=3 \
  CMD node -e "fetch('http://127.0.0.1:' + (process.env.PORT || 3000) + '/health').then(r => process.exit(r.ok ? 0 : 1)).catch(() => process.exit(1))"

# Aplica las migraciones pendientes y arranca. exec deja a node como proceso principal,
# para que reciba el aviso de apagado de Docker y cierre bien.
# Prisma se llama directo y no con npx, que al arrancar avisa de versiones nuevas de npm
CMD ["sh", "-c", "prisma migrate deploy && exec node --import tsx src/server.ts"]
