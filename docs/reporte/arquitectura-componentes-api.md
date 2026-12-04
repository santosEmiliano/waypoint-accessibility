# Reporte técnico: arquitectura, diagrama de componentes y API REST

Secciones 8, 9 y 11 del PDF (issue #69). Es el trabajo de Harim Dueñas en el backend: el contrato de la API, el servidor en Express, las rutas con sus controladores y el despliegue en `api.waypoint.lifestyle`. La base de datos, el droplet (#44) y las sesiones con su token (#22) son de Julián, y la app y la web son de Santos; cuando una decisión de ellos aparece aquí, se dice de quién es.

## 1. Arquitectura del sistema

### 1.1 La forma general

![Arquitectura de Waypoint](diagramas/arquitectura.png)

*Figura 1. Arquitectura de Waypoint: los dispositivos, el servidor en DigitalOcean y los servicios externos. Fuente en `diagramas/arquitectura.mmd`.*

El PDF pide una arquitectura cliente-servidor con tres piezas: la app en Flutter, un backend con API REST y una base de datos relacional central. Waypoint tiene exactamente esas tres, más dos cosas que se fueron agregando cuando hicieron falta: Redis, para lo que tiene que vencer solo, y Resend, para mandar el código de verificación al correo.

La app de Santos es un solo proyecto de Flutter que corre en iPhone, en macOS y en el navegador. El PDF pide Android; el profesor autorizó usar iPhone en su lugar (issue #3). Las tres versiones hablan con la misma API y ven los mismos datos, porque ninguna guarda nada que valga más que lo que tiene el servidor.

Todo lo demás vive en un droplet de DigitalOcean con Ubuntu, en contenedores de Docker. Lo único que se ve desde internet son los puertos 80 y 443 de Caddy, que reparte por dominio: `waypoint.lifestyle` devuelve los archivos de la web y `api.waypoint.lifestyle` llega a la API. La API es la única que habla con MySQL, con Redis y con la carpeta de las fotos.

### 1.2 La app nunca toca la base de datos

La sección 4.3 del PDF lo pide y fue la primera regla que se fijó en el contrato: la app no tiene credenciales de MySQL ni sabe dónde está. Todo lo que guarda o consulta pasa por la API, que revisa el token, el rol y los datos antes de llegar a la BD.

Esto no es solo orden. Si los permisos vivieran en la app, bastaría con llamar a la API desde Postman o con `curl` para saltárselos. Como viven en el backend, quien llame a la API por fuera se topa con las mismas reglas que la app, y esconder un botón en Flutter es solo una cuestión de diseño, no de seguridad. Así lo pide también la sección 5.1 ("no será suficiente ocultar botones desde Flutter").

### 1.3 Node con Express, y el cambio a TypeScript

De las tecnologías que permite el PDF se eligió Node.js con Express, porque es el backend que Harim ya manejaba y porque Express arma cada ruta como una cadena de funciones chicas: autenticar, revisar el rol, validar y atender. Esa cadena es justo la forma en que se repartió el trabajo con Julián, que hizo los middlewares mientras las rutas y los controladores se hacían aparte (sección 2).

El servidor base (#17, PR #93) arrancó en JavaScript con módulos ESM, porque el plan era revisar las fotos con la librería `file-type` y esa librería solo funciona así. Para leer el `.env` se usó `--env-file` de Node en lugar de `dotenv`, que hace lo mismo sin agregar una dependencia, y por eso el backend pide Node 22.12 o superior.

Unos días después, al conectar la BD (#18, PR #98), se pasó todo a TypeScript. Julián ya había hecho la capa de datos con Prisma, que genera los tipos de cada tabla, y tener la API en JavaScript dejaba esos tipos sin usar. Con TypeScript, `npm run typecheck` avisa si un controlador manda un campo que no existe o usa mal una función de la BD. El código corre directamente con `tsx`, sin un paso de compilación aparte: lo que se prueba en local es el mismo archivo que corre en el servidor.

`file-type` al final no se usó. Cuando se hizo la subida de fotos (#45), el contrato ya solo aceptaba JPEG, y para saber si un archivo es JPEG basta revisar sus tres primeros bytes (`FF D8 FF`). Una dependencia completa para eso no valía la pena.

### 1.4 Una base de datos y un Redis, cada uno para lo suyo

MySQL guarda todo lo que tiene que durar: usuarios, reportes, fotos (solo la ruta), estados e historial. El modelo y las funciones para consultarlo son de Julián y están en su parte.

Redis guarda lo que se consulta en casi cada petición y tiene que desaparecer después de un tiempo:

| Qué | Cuánto dura | Quién lo hizo |
|---|---|---|
| La sesión de cada token | 8 horas, o hasta que se cierra sesión | Julián (#22) |
| Los intentos fallidos de login de cada correo | 15 minutos | Harim (#24) |
| Las fotos subidas por cada usuario | 1 hora | Harim (#130) |
| Los registros que todavía no confirman su correo, con su código | 10 minutos | Harim (#140) |
| Los códigos mandados a cada correo | 60 segundos entre uno y otro, y 5 por hora | Harim (#140) |

Guardar esto en MySQL habría obligado a escribir en la BD en cada petición y a tener una tarea que borrara lo vencido. En Redis cada dato se guarda con su tiempo de vida y se borra solo.

El caso del registro fue una decisión aparte. Cuando se agregó la verificación del correo (#140) había dos caminos: agregar una columna "verificado" a la tabla de usuarios, o no crear la cuenta hasta que llegue el código. Se eligió el segundo. El registro pendiente vive en Redis con el nombre, el hash de la contraseña y el código, y la cuenta se crea en MySQL hasta que el código es correcto. Así la BD de Julián no cambió, y una cuenta que nunca confirmó su correo no ocupa un renglón ni bloquea ese correo para siempre: a los 10 minutos desaparece.

### 1.5 Caddy y no Nginx con Certbot

Para el HTTPS se pensó primero en lo de siempre: Nginx como proxy y Certbot para el certificado de Let's Encrypt, con su tarea de renovación. Se eligió Caddy, que saca y renueva el certificado solo, con un `Caddyfile` de unas cuantas líneas (`caddy/Caddyfile`). Además de pasar las peticiones a la API, Caddy:

- manda a HTTPS lo que llega por HTTP y agrega `Strict-Transport-Security`, para que el navegador ya no intente entrar por HTTP;
- corta antes de llegar a la API cualquier cuerpo de más de 6 MB, con el mismo JSON de error que daría el backend (`413 ARCHIVO_DEMASIADO_GRANDE`);
- comprime las respuestas y quita los encabezados `Server` y `Via`, que dicen qué software corre en el servidor;
- sirve los archivos de la web de Santos en `waypoint.lifestyle`.

La web y la API quedaron en dominios distintos y no en uno solo con rutas (`waypoint.lifestyle/api`). Así cada una se publica por separado: Santos sube una web nueva sin tocar la API, y la API se despliega sin tocar la web. El costo es que el navegador trata a la API como otro origen, y la API tiene que permitir el de la web con CORS (`CORS_ORIGIN=https://waypoint.lifestyle`). Sin esa variable la API no acepta a ningún navegador, que es lo más seguro si alguien olvida configurarla.

### 1.6 Resend para el correo

DigitalOcean bloquea los puertos de correo (25, 465 y 587) en los droplets, así que no se podía mandar correo de la forma tradicional. Resend se usa con una petición HTTPS a su API, que sale por el 443 como cualquier otra. El dominio quedó verificado en Hostinger con SPF, DKIM y DMARC. Para DMARC se puso `p=reject`, que le pide al servidor que recibe rechazar un correo falso con nuestro dominio, aunque Resend sugiere empezar con `p=none`, que solo lo reporta.

En local no hace falta la llave de Resend: sin ella, el código sale en la consola de la API y se puede probar el registro completo sin mandar correos. En el servidor, si falta la llave o Resend no contesta en 10 segundos, el registro responde `503 CORREO_NO_ENVIADO` y la persona puede intentar otra vez enseguida.

### 1.7 Una petición de punta a punta

Lo que pasa cuando un operador pasa el reporte 7 a En análisis desde la app (`PATCH /reportes/7/estado`):

1. La app manda la petición a `https://api.waypoint.lifestyle` con el token en `Authorization: Bearer`. El dominio apunta a la IP del droplet con un registro `A` en Hostinger.
2. Caddy recibe la conexión cifrada, revisa que el cuerpo no pase de 6 MB y la pasa a la API por la red interna de Docker (`backend:3000`).
3. Express agrega `X-Content-Type-Options: nosniff`, revisa el origen si viene de un navegador, lee el JSON (máximo 20 KB) y limpia los textos.
4. La ruta corre su cadena: `autenticar` revisa el token y que su sesión siga en Redis; `soloOperador` revisa que el rol, leído de la BD y no del token, sea operador; `validar` revisa que `id_estado` sea un número.
5. El controlador revisa las reglas del sistema: que el reporte exista, que este operador lo tenga asignado y que el estado pedido sea el siguiente.
6. La función de Julián cambia el estado con el estado actual como condición y escribe el movimiento en el historial, en una sola transacción.
7. La API responde `200` con el reporte ya actualizado, y Caddy lo comprime y lo devuelve cifrado.

Si algo falla en cualquier paso, la respuesta sale con el mismo formato de error y los pasos siguientes ya no corren. Los pasos 3 y 4 son los middlewares de Julián; el 5 es el controlador (sección 3).

### 1.8 Cómo llega un cambio al servidor

El backend corre en Docker junto a MySQL y Redis (#47, PR #133). Hay dos archivos de Compose: `docker-compose.yml`, con la BD y Redis, que se usa igual en local, y `docker-compose.prod.yml`, que agrega la API y Caddy solo en el servidor. El de producción arma `DATABASE_URL` y `REDIS_URL` de la API con los nombres de los servicios (`mysql`, `redis`), así que el `.env` del servidor no se toca y sigue sirviendo para entrar a la BD con un túnel SSH. La API solo recibe las variables que usa: nunca ve la contraseña de administrador de MySQL.

Un cambio llega al servidor solo después de mergearse a `main` con un PR revisado. Ahí se corre `./scripts/desplegar.sh`, que revisa que el servidor esté en `main` y sin cambios hechos a mano, trae lo último con `git pull --ff-only`, levanta los contenedores, espera a que todos respondan su revisión de salud y prueba `https://api.waypoint.lifestyle/health` antes de darse por bueno. La API aplica sola las migraciones nuevas de la BD al arrancar.

Lo que costó pensar fue cuándo reconstruir la imagen de la API. Cada reconstrucción da una imagen nueva aunque el código sea igual, y cambiar de imagen deja la API unos segundos sin responder. Por eso `desplegar.sh` guarda el último commit que se desplegó bien y solo reconstruye si cambió algo dentro de `backend/`. Si solo cambió el `Caddyfile`, Caddy vuelve a leer su configuración sin cortar las conexiones abiertas.

La imagen pesa cerca de 1 GB porque lleva las dependencias de desarrollo. Se pudo haber compilado el TypeScript y dejado solo lo necesario, pero el servidor corre con `tsx` y aplica las migraciones con la herramienta de Prisma, que también es de desarrollo. Se prefirió una imagen grande a tener dos formas distintas de correr el código, una en local y otra en el servidor.

Para dejar la BD vacía hay otro script, `reiniciar-bd.sh`, que pide escribir `BORRAR` antes de hacer nada y siempre corre la semilla: los catálogos y un solo operador. Se descartó una semilla con usuarios y reportes de prueba: la BD de producción arranca limpia, y los datos de la demostración los prepara otra persona del equipo.

### 1.9 Seguridad del servidor

El droplet es de Julián (#44), y su firewall de DigitalOcean deja pasar solo el 22 (SSH), el 80 y el 443. Del lado de la API se cuidó lo siguiente:

- **La API no publica puertos.** Solo Caddy le llega, por la red interna de Docker. MySQL y Redis se publican solo en `127.0.0.1`, porque Docker se salta las reglas de `ufw` en los puertos que publica; para entrar a ellos desde una computadora se abre un túnel SSH.
- **La API corre sin permisos de administrador** dentro de su contenedor (`USER node`).
- **Los secretos no están en el repositorio.** La contraseña de la BD, la de Redis, el secreto de los tokens y la llave de Resend viven solo en el `.env` del servidor. En el #77 se revisaron los 298 commits de todas las ramas con gitleaks y no apareció ningún secreto real.
- **Menos información para un atacante.** Express ya no manda `X-Powered-By` y Caddy quita `Server` y `Via`. Ningún error de la API muestra consultas, trazas ni rutas de archivos (sección 3.7).

El detalle de cada configuración está en `docs/despliegue-backend.md`, `docs/despliegue-bd.md`, `docs/acceso-servidor.md` y `docs/correo.md`.

## 2. Diagrama de componentes

![Componentes del backend de Waypoint](diagramas/componentes.png)

*Figura 2. Componentes del backend. En naranja lo que hizo Harim y en morado lo que hizo Julián; en verde dónde se guardan los datos. Fuente en `diagramas/componentes.mmd`.*

### 2.1 Cómo se lee

Una petición entra por arriba y baja. `app.ts` aplica lo que vale para todas las rutas, `sanitizar` limpia los textos, la ruta elige su cadena de middlewares y al final llega a un controlador, que es el único que decide qué responder. Abajo de los controladores quedan las piezas que no saben nada de HTTP: el token y las sesiones, el registro pendiente y el correo, el formato de error y la capa de datos. Ninguna de ellas recibe un `Request` ni manda un `Response`.

Las fotos tienen un camino aparte. Para subirlas, la petición pasa por la ruta de evidencias con todos sus filtros y el controlador escribe el archivo en la carpeta. Para verlas, `GET /uploads/<archivo>` las sirve como archivos estáticos desde `app.ts`, sin pasar por ninguna ruta ni controlador.

### 2.2 Qué hace cada componente

| Componente | Archivos | Qué hace | Quién |
|---|---|---|---|
| Entrada | `app.ts`, `server.ts` | Arma la cadena global: quita `X-Powered-By`, agrega `nosniff`, CORS, el JSON de 20 KB, `/health` y `/uploads`. `server.ts` prueba la BD antes de abrir el puerto | Harim |
| Sanitización | `middlewares/sanitizacion.ts` | Quita del texto lo que nunca escribe una persona: caracteres de control e invisibles, etiquetas HTML y llaves como `__proto__`. Las contraseñas no se tocan | Julián |
| Rutas | `routes/auth.ts`, `catalogos.ts`, `reportes.ts`, `evidencias.ts` | Una línea por ruta: método, dirección y la cadena de funciones que la atiende | Harim |
| Autenticación y roles | `auth/middleware.ts` | `autenticar` revisa el token y su sesión en Redis y lee al usuario de la BD; `requerirRol` y `soloOperador` revisan el rol | Julián |
| Validación | `middlewares/validacion.ts`, `esquemas.ts` | Revisa el cuerpo, los parámetros y la URL contra el esquema de cada ruta y responde `400 VALIDACION` con `campos` | Julián (Harim agregó los esquemas del correo) |
| Límite de subidas | `middlewares/limite-subidas.ts` | Cuenta las fotos de cada usuario por hora en Redis | Harim |
| Recepción de la foto | `middlewares/subida.ts` | Lee la foto con Multer, en memoria, con un solo archivo y 5 MB como máximo | Harim |
| Controladores | `controllers/auth.ts`, `catalogos.ts`, `reportes.ts`, `evidencias.ts` | Las reglas del sistema y la respuesta de cada ruta | Harim |
| Token y sesiones | `auth/token.ts`, `sesiones.ts`, `contrasenas.ts` | El JWT, su sesión en Redis y el hash de la contraseña con bcrypt | Julián |
| Registro pendiente y correo | `auth/registro-pendiente.ts`, `correo.ts` | Guarda el registro hasta que llega el código y manda el correo por Resend | Harim |
| Errores | `errores.ts` | `enviarError`, el `404` de las rutas que no existen y el manejador que convierte cualquier falla en un error limpio | Harim |
| Datos | `db/*.ts` | Una función por cada consulta, con Prisma. Las que escriben también guardan el historial en la misma transacción | Julián |

### 2.3 Por qué se partió así

**Rutas y controladores en carpetas separadas.** Las carpetas `routes/` y `controllers/` nacieron con la autenticación (#24) y desde ahí cada recurso tiene un archivo en cada una. En el archivo de rutas se ve en una sola pantalla qué rutas hay y qué revisa cada una antes de llegar al controlador, por ejemplo:

```ts
rutasReportes.patch("/:id/estado", autenticar, soloOperador, validar(esquemas.cambiarEstado), cambiarEstado);
```

Quien quiera saber si una ruta pide ser operador lo lee ahí, sin abrir el controlador. Todos los controladores siguen la misma forma: un encabezado `== CONTROLADOR X ==` y las secciones de importaciones, constantes y funciones.

**El orden de la cadena importa.** `autenticar` va primero en todas las rutas protegidas, así que una petición sin token nunca llega a validar ni a leer la BD. En la subida de fotos, `limitarSubidas` va antes de `recibirImagen`: si el usuario ya pasó de 30 fotos en la hora, se le responde `429` antes de recibir los 5 MB de la foto en memoria. Y `GET /reportes/resumen` se declara antes de `GET /reportes/:id`, porque si no, Express toma "resumen" como si fuera un id.

**El controlador traduce, la capa de datos no.** Las funciones de Julián devuelven resultados como `no_encontrado`, `no_editable` o `sin_permiso`, o el número de filas que cambiaron, y el controlador decide qué código HTTP les toca. Así la capa de datos se prueba sin levantar un servidor y el contrato de la API vive en un solo lugar.

**La respuesta se arma campo por campo.** Prisma devuelve los nombres en camelCase (`nombreUsuario`) y el contrato los pide como en la BD (`nombre_usuario`). En lugar de convertir el objeto completo, cada recurso tiene su función (`usuarioRespuesta`, `reporteRespuesta`, `historialRespuesta`, `evidenciaRespuesta`) que copia uno por uno los campos que van en la respuesta. Por eso el hash de la contraseña no puede salir por accidente: aunque una consulta lo trajera, ninguna de esas funciones lo copia.

**Un solo formato de error para todo.** Todos los errores pasan por `enviarError` o por el manejador de `errores.ts`, así que la app tiene un solo lugar donde leerlos (`ErrorApi`, en la parte de Santos). El manejador va al final de la cadena y atrapa lo que nadie esperaba: responde `500 ERROR_INTERNO` sin detalles y deja el error completo en la consola del servidor.

**Las fotos en archivos propios.** Las evidencias tienen su propio archivo de rutas y su propio controlador aunque cuelgan de `/reportes/:id`. Se hizo así porque la subida (#45, PR #126) se programó al mismo tiempo que la administración (#36 a #38, PR #125), que tocaba los archivos de reportes, y separarlas evitó un conflicto entre las dos ramas.

**Las piezas con Redis se pueden cambiar en las pruebas.** El almacén de sesiones de Julián tiene una versión en memoria, y `autenticar` recibe por parámetro dónde buscar la sesión y el usuario. Con eso las pruebas de las rutas corren sin Redis ni MySQL cuando no hace falta, y las que sí necesitan la BD se marcan como de integración.
