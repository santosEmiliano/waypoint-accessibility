# Reporte técnico: arquitectura, diagrama de componentes y API REST

Secciones 8, 9 y 11 del PDF. Parte realizada por Harim Dueñas la cual trabajo en el backend: El contrato de la API, el servidor en Express, las rutas con sus controladores y el despliegue en `api.waypoint.lifestyle`. La base de datos, el droplet (#44) y las sesiones con su token (#22) son de Julián, y la app y la web son de Santos, cuando una decisión de ellos aparece aquí, se dice de quién es.

## 1. Arquitectura del sistema

### 1.1 La forma general

![Arquitectura de Waypoint](diagramas/arquitectura.png)

*Figura 1. Arquitectura de Waypoint: los dispositivos, el servidor en DigitalOcean y los servicios externos.*

El PDF pide una arquitectura cliente-servidor con tres piezas: La app en Flutter, un backend con API REST y una base de datos relacional central. Waypoint tiene exactamente esas tres, más dos cosas que se fueron agregando cuando hicieron falta: Redis, para lo que tiene que vencer solo, y Resend, para mandar el código de verificación al correo.

La app de Santos es un solo proyecto de Flutter que corre en iPhone, en macOS y en el navegador. El PDF pide Android, y el profesor autorizó en clase usar iPhone en su lugar. Las tres versiones hablan con la misma API y ven los mismos datos, porque ninguna guarda nada que valga más que lo que tiene el servidor.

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

- manda a HTTPS lo que llega por HTTP y agrega `Strict-Transport-Security`, para que el navegador ya no intente entrar por HTTP,
- corta antes de llegar a la API cualquier cuerpo de más de 6 MB, con el mismo JSON de error que daría el backend (`413 ARCHIVO_DEMASIADO_GRANDE`),
- comprime las respuestas y quita los encabezados `Server` y `Via`, que dicen qué software corre en el servidor,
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
4. La ruta corre su cadena: `autenticar` revisa el token y que su sesión siga en Redis, `soloOperador` revisa que el rol, leído de la BD y no del token, sea operador, `validar` revisa que `id_estado` sea un número.
5. El controlador revisa las reglas del sistema: que el reporte exista, que este operador lo tenga asignado y que el estado pedido sea el siguiente.
6. La función de Julián cambia el estado con el estado actual como condición y escribe el movimiento en el historial, en una sola transacción.
7. La API responde `200` con el reporte ya actualizado, y Caddy lo comprime y lo devuelve cifrado.

Si algo falla en cualquier paso, la respuesta sale con el mismo formato de error y los pasos siguientes ya no corren. Los pasos 3 y 4 son los middlewares de Julián, el 5 es el controlador (sección 3).

### 1.8 Cómo llega un cambio al servidor

El backend corre en Docker junto a MySQL y Redis (#47, PR #133). Hay dos archivos de Compose: `docker-compose.yml`, con la BD y Redis, que se usa igual en local, y `docker-compose.prod.yml`, que agrega la API y Caddy solo en el servidor. El de producción arma `DATABASE_URL` y `REDIS_URL` de la API con los nombres de los servicios (`mysql`, `redis`), así que el `.env` del servidor no se toca y sigue sirviendo para entrar a la BD con un túnel SSH. La API solo recibe las variables que usa: nunca ve la contraseña de administrador de MySQL.

Un cambio llega al servidor solo después de mergearse a `main` con un PR revisado. Ahí se corre `./scripts/desplegar.sh`, que revisa que el servidor esté en `main` y sin cambios hechos a mano, trae lo último con `git pull --ff-only`, levanta los contenedores, espera a que todos respondan su revisión de salud y prueba `https://api.waypoint.lifestyle/health` antes de darse por bueno. La API aplica sola las migraciones nuevas de la BD al arrancar.

Lo que costó pensar fue cuándo reconstruir la imagen de la API. Cada reconstrucción da una imagen nueva aunque el código sea igual, y cambiar de imagen deja la API unos segundos sin responder. Por eso `desplegar.sh` guarda el último commit que se desplegó bien y solo reconstruye si cambió algo dentro de `backend/`. Si solo cambió el `Caddyfile`, Caddy vuelve a leer su configuración sin cortar las conexiones abiertas.

La imagen pesa cerca de 1 GB porque lleva las dependencias de desarrollo. Se pudo haber compilado el TypeScript y dejado solo lo necesario, pero el servidor corre con `tsx` y aplica las migraciones con la herramienta de Prisma, que también es de desarrollo. Se prefirió una imagen grande a tener dos formas distintas de correr el código, una en local y otra en el servidor.

Para dejar la BD vacía hay otro script, `reiniciar-bd.sh`, que pide escribir `BORRAR` antes de hacer nada y siempre corre la semilla: los catálogos y un solo operador. Se descartó una semilla con usuarios y reportes de prueba: la BD de producción arranca limpia, y los datos de la demostración los prepara otra persona del equipo.

### 1.9 Seguridad del servidor

El droplet es de Julián (#44), y su firewall de DigitalOcean deja pasar solo el 22 (SSH), el 80 y el 443. Del lado de la API se cuidó lo siguiente:

- **La API no publica puertos.** Solo Caddy le llega, por la red interna de Docker. MySQL y Redis se publican solo en `127.0.0.1`, porque Docker se salta las reglas de `ufw` en los puertos que publica, para entrar a ellos desde una computadora se abre un túnel SSH.
- **La API corre sin permisos de administrador** dentro de su contenedor (`USER node`).
- **Los secretos no están en el repositorio.** La contraseña de la BD, la de Redis, el secreto de los tokens y la llave de Resend viven solo en el `.env` del servidor. En el #77 se revisaron los 298 commits de todas las ramas con gitleaks y no apareció ningún secreto real.
- **Menos información para un atacante.** Express ya no manda `X-Powered-By` y Caddy quita `Server` y `Via`. Ningún error de la API muestra consultas, trazas ni rutas de archivos (sección 3.7).

El detalle de cada configuración está en `docs/despliegue-backend.md`, `docs/despliegue-bd.md`, `docs/acceso-servidor.md` y `docs/correo.md`.

## 2. Diagrama de componentes

![Componentes del backend de Waypoint](diagramas/componentes.png)

*Figura 2. Componentes del backend. En naranja lo que hizo Harim y en morado lo que hizo Julián, en verde dónde se guardan los datos. Fuente en `diagramas/componentes.mmd`.*

### 2.1 Cómo se lee

Una petición entra por arriba y baja. `app.ts` aplica lo que vale para todas las rutas, `sanitizar` limpia los textos, la ruta elige su cadena de middlewares y al final llega a un controlador, que es el único que decide qué responder. Abajo de los controladores quedan las piezas que no saben nada de HTTP: el token y las sesiones, el registro pendiente y el correo, el formato de error y la capa de datos. Ninguna de ellas recibe un `Request` ni manda un `Response`.

Las fotos tienen un camino aparte. Para subirlas, la petición pasa por la ruta de evidencias con todos sus filtros y el controlador escribe el archivo en la carpeta. Para verlas, `GET /uploads/<archivo>` las sirve como archivos estáticos desde `app.ts`, sin pasar por ninguna ruta ni controlador.

### 2.2 Qué hace cada componente

| Componente | Archivos | Qué hace | Quién |
|---|---|---|---|
| Entrada | `app.ts`, `server.ts` | Arma la cadena global: quita `X-Powered-By`, agrega `nosniff`, CORS, el JSON de 20 KB, `/health` y `/uploads`. `server.ts` prueba la BD antes de abrir el puerto | Harim |
| Sanitización | `middlewares/sanitizacion.ts` | Quita del texto lo que nunca escribe una persona: caracteres de control e invisibles, etiquetas HTML y llaves como `__proto__`. Las contraseñas no se tocan | Julián |
| Rutas | `routes/auth.ts`, `catalogos.ts`, `reportes.ts`, `evidencias.ts` | Una línea por ruta: método, dirección y la cadena de funciones que la atiende | Harim |
| Autenticación y roles | `auth/middleware.ts` | `autenticar` revisa el token y su sesión en Redis y lee al usuario de la BD, `requerirRol` y `soloOperador` revisan el rol | Julián |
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

## 3. Descripción de la API REST

La API vive en `https://api.waypoint.lifestyle` y tiene 21 rutas más `GET /health`. La petición, la respuesta y los errores de cada ruta, con ejemplos, están en `docs/api.md`, aquí van las decisiones.

### 3.1 Del borrador al contrato final

La API se diseñó antes de programarla. Entre el 18 y el 19 de noviembre se subió primero un borrador con 20 rutas y un diagrama del flujo (#6, PR #84), y después el contrato v1 (#9, PR #87): 19 rutas, sin contar `GET /health` ni las imágenes de `/uploads`, cada una con su petición, su respuesta y sus errores. Después de la reunión del equipo quedaron 18, y con los cambios posteriores (la verificación del correo y el resumen) llegaron a las 21 de hoy. Con ese contrato Santos pudo hacer las pantallas contra datos falsos mientras el backend no existía, y Julián supo qué funciones de la BD iba a necesitar cada ruta.

Entre el borrador y la reunión del equipo que cerró el contrato (#10, PR #90) cambiaron varias cosas:

| Lo que decía el borrador | Cómo quedó | Por qué |
|---|---|---|
| Un rol `admin` | `operador` | El modelo de Julián y el PDF usan "operador" |
| JSON en camelCase (`nombreUsuario`) | Los mismos nombres de la BD, en snake_case con sufijo (`nombre_usuario`) | La app, la API y la BD usan los mismos nombres y nadie tiene que acordarse de dos |
| Cancelar con `DELETE /reportes/:id` | `PATCH /reportes/:id/cancelar`, con una razón opcional | El reporte no se borra, solo se marca como cancelado, y la razón necesita un cuerpo |
| `DELETE` para quitar una foto | Se quitó: una foto no se borra | Es evidencia del reporte. Si se subió una por error, se sube otra |
| Imágenes que pedían el token | `/uploads` público, con nombres UUID | Así la app las muestra igual en iPhone, macOS y web sin mandar el token en cada imagen |
| Fotos en JPG o PNG | Solo JPEG | La app convierte todo a JPEG antes de subirlo, también las fotos HEIC del iPhone |

Después, cada PR del backend actualizó el contrato con lo que cambió en el código: el límite del login (#24), la paginación y el resumen (#30), los errores de las fotos (#45), sus límites y `nosniff` (#130) y la verificación del correo (#140). Al final se revisó todo el documento contra el código (#58, PR #146): las 21 rutas y los 24 códigos de error coincidían.

### 3.2 Convenciones de toda la API

- **JSON en las dos direcciones**, salvo la subida de fotos (`multipart/form-data`) y las imágenes de `/uploads`.
- **Los nombres de los campos son los de la BD** (`titulo_reporte`, `id_categoria`) y las fechas van en ISO 8601 (`2026-11-19T18:30:00Z`). `contrasena_usuario` nunca aparece en una respuesta.
- **El token va en `Authorization: Bearer <token>`.** Sin él, o con uno vencido o cerrado, cualquier ruta protegida responde `401 NO_AUTENTICADO` y la app regresa al login.
- **Cada recurso responde envuelto**: `{ "reporte": {...} }`, `{ "reportes": [...] }`, `{ "historial": [...] }`. La única excepción es el resumen, que es un arreglo suelto porque así lo acordaron Santos y Julián antes de que se programara, y no se quiso reabrir el acuerdo.
- **Los errores tienen siempre la misma forma**, sin importar el código HTTP:

```json
{ "error": { "codigo": "REPORTE_YA_ASIGNADO", "mensaje": "Otro operador ya tomó este reporte" } }
```

`codigo` es fijo y en mayúsculas, para que la app decida qué hacer, `mensaje` es texto para mostrarle a la persona. Los errores de validación agregan `campos`, con el problema de cada campo del formulario, y la app de Santos lo pinta debajo de su campo.

Los códigos HTTP se usan con el mismo criterio en todas las rutas:

| Código | Cuándo |
|---|---|
| `200` | Salió bien y devuelve datos |
| `201` | Se creó algo: una cuenta, un reporte, una foto o una acción correctiva |
| `202` | Se aceptó, pero falta un paso: el registro mandó el código y la cuenta se crea al verificarlo |
| `204` | Salió bien y no hay nada que devolver (cerrar sesión) |
| `400` | La petición está mal formada o un campo no pasa la validación |
| `401` | No hay sesión válida, o el correo y la contraseña no coinciden |
| `403` | El rol no puede usar esa ruta, o el operador no es el asignado |
| `404` | No existe, o es un reporte de otra persona |
| `409` | Un choque con otra persona: otro operador tomó el reporte primero, alguien ya lo movió o el correo ya tiene cuenta |
| `422` | La petición está bien formada pero rompe una regla del sistema: saltarse un estado, resolver sin foto, editar un reporte que ya se está atendiendo |
| `429` | Demasiados intentos, trae `Retry-After` con los segundos que faltan |
| `500`, `503`, `507` | Una falla del servidor, del correo o falta de espacio en el disco |

La línea entre `409` y `422` quedó así: `409` es cuando otra persona llegó primero y basta con volver a consultar, `422` es cuando la regla no lo va a permitir aunque se repita la petición. La app de Santos muestra el mensaje en los dos casos, y con un `409` además vuelve a cargar el reporte.

### 3.3 Las operaciones de la sección 5.3 del PDF

| Operación que pide el PDF | Ruta | Quién puede |
|---|---|---|
| Registrar información nueva | `POST /reportes` y luego `POST /reportes/:id/evidencias` para cada foto | El usuario crea, las fotos las sube el creador o el operador asignado |
| Consultar registros existentes | `GET /reportes` (lista), `GET /reportes/:id` (detalle) y `GET /reportes/:id/evidencias` (fotos) | El usuario ve solo los suyos, el operador ve todos |
| Modificar información autorizada | `PUT /reportes/:id` | Solo el creador, y solo mientras el reporte está en Reportado |
| | `PATCH /reportes/:id/asignar`, `PATCH /reportes/:id/estado` y `POST /reportes/:id/acciones` | Solo el operador, el estado y las acciones, solo el asignado |
| | `PUT /auth/usuario` | Cada quien su nombre y su contraseña |
| Eliminar o cancelar registros, cuando corresponda | `PATCH /reportes/:id/cancelar` | Solo el creador, y solo en Reportado. No se borra de la BD |
| Buscar y filtrar información | `GET /reportes?q=&id_estado=&id_categoria=&cancelados=`, con páginas (`limite`, `desde`, `orden`) | Los dos roles, cada uno sobre lo que puede ver |
| Consultar el estado de un registro | `GET /reportes/:id` trae `estado` con su nombre y su orden, `GET /reportes/resumen` cuenta cuántos hay en cada estado, `GET /estados` da los cuatro en orden | Los dos roles |
| Visualizar el historial de modificaciones | `GET /reportes/:id/historial` | El creador del reporte y los operadores |

Las demás secciones del PDF que toca la API:

| Requisito del PDF | Cómo se cumple |
|---|---|
| 5.1, dos roles con permisos comprobados en el backend | `usuario` y `operador`. Cada ruta revisa el token y el rol en el backend (sección 3.5) |
| 5.1, autenticación y contraseñas sin texto plano | Login con token y sesión en Redis, contraseñas bcrypt (sección 3.4.1) | 
| 5.4, cuatro estados y transiciones validadas | Reportado, En análisis, En atención y Resuelto. Solo se avanza un paso, nunca se retrocede (sección 3.4.4) |
| 5.4, cada cambio de estado en el historial | La misma transacción que cambia el estado escribe el renglón del historial |
| Regla del sistema 8: no se finaliza sin foto de la atención | `PATCH /reportes/:id/estado` responde `422 FALTA_EVIDENCIA_ATENCION` si se pide Resuelto sin una foto de tipo `atencion` |
| 4.3, la app no se conecta a la BD | Todo pasa por la API (sección 1.2) |
| 4.4, las modificaciones son consistentes entre dispositivos | Asignar y cambiar de estado llevan una condición en la BD, si otro llegó primero, responde `409` en lugar de pisar el cambio (sección 3.4.4) |

### 3.4 Los grupos de rutas

#### 3.4.1 Acceso y cuenta

| Método y ruta | Quién | Responde |
|---|---|---|
| `GET /health` | Público | `200 { "estado": "ok" }` |
| `POST /auth/registro` | Público | `202`: mandó el código al correo |
| `POST /auth/verificar` | Público | `201` con el token y el usuario: la cuenta se creó |
| `POST /auth/reenviar-codigo` | Público | `202`: mandó otro código |
| `POST /auth/login` | Público | `200` con el token y el usuario |
| `GET /auth/usuario` | Con sesión | `200` con el usuario y su rol |
| `PUT /auth/usuario` | Con sesión | `200` con el usuario actualizado |
| `POST /auth/logout` | Público (manda el token si lo tiene) | `204` siempre |

El token y su sesión en Redis son de Julián (#22): un JWT que vence a las 8 horas y que solo sirve mientras su sesión exista. Las rutas que lo usan son de Harim (#24), y casi todas sus decisiones salieron de pensar qué le sirve a alguien que quiere entrar a una cuenta ajena.

**El login no dice si el correo existe.** Un correo que no está registrado y una contraseña incorrecta responden exactamente igual: `401 CREDENCIALES_INVALIDAS`, "Correo o contraseña incorrectos". Tampoco se distinguen por el tiempo: cuando el correo no existe, se compara la contraseña contra un hash inventado (el `HASH_FALSO` de Julián), así que tarda lo mismo que con un correo real.

**El login limita los intentos por correo.** Después de 5 intentos fallidos con el mismo correo en 15 minutos responde `429 DEMASIADOS_INTENTOS`, con `Retry-After`, aunque la contraseña sea la correcta. El intento se cuenta en Redis antes de comparar la contraseña: si se contara después, diez peticiones mandadas al mismo tiempo pasarían todas antes de que el contador llegara a 5. Un login correcto reinicia el contador. Por qué el límite es por correo y no por dirección IP se explica en la sección 4.1.

**La cuenta se crea hasta que se confirma el correo** (#140). El registro guarda en Redis el nombre, el hash de la contraseña y un código de 6 dígitos, manda el código por correo y responde `202`. La cuenta se crea en MySQL cuando llega el código correcto, y en ese momento la API ya responde con el token, para que la persona no tenga que volver a escribir su contraseña. Varias decisiones salieron de aquí:

- El código no se guarda tal cual, sino firmado con HMAC usando el secreto del servidor y el correo. Con un hash normal, alguien que viera Redis podría probar el millón de códigos posibles en segundos, sin el secreto no puede.
- Revisar el código, contar el fallo y consumir el registro pendiente se hace en un solo paso dentro de Redis, con un script. Sin eso, dos peticiones al mismo tiempo con el código correcto podían crear dos cuentas.
- Hay límites para que nadie use el registro para llenar de correos la bandeja de otra persona: 5 intentos por código, un código cada 60 segundos y 5 por hora a un mismo correo. Pasados, responde `429 DEMASIADOS_CODIGOS` con `Retry-After`. Un código vence a los 10 minutos.
- Si Resend no pudo mandar el correo, responde `503 CORREO_NO_ENVIADO` y se quita la espera de 60 segundos, porque la persona no recibió nada y tiene que poder intentar de nuevo enseguida. El envío sí cuenta en el límite de la hora.

**Cerrar sesión invalida el token en el servidor.** Fue idea de Harim desde el contrato v1: si alguien interceptó el token, deja de servir en cuanto su dueño cierra sesión, aunque todavía no venza. `POST /auth/logout` no pasa por `autenticar` y responde `204` siempre, aunque el token falte o ya no sirva. Si respondiera `401` con un token vencido, la app tendría que tratar el error de una acción que para la persona ya terminó.

**Cambiar la contraseña pide la actual**, y si no coincide responde `422 CONTRASENA_INCORRECTA` y no `401`. Con un `401` la app de Santos pensaría que la sesión venció y sacaría a la persona al login por escribir mal su contraseña.

#### 3.4.2 Catálogos

| Método y ruta | Quién | Responde |
|---|---|---|
| `GET /categorias` | Con sesión | `200` con las categorías, por id |
| `GET /estados` | Con sesión | `200` con los cuatro estados en su orden |

Son de solo lectura: las categorías y los estados los crea la semilla de la BD (#31). Existen para que la app no tenga escritos los nombres en su código: si mañana se agrega una categoría, aparece en el formulario sin publicar otra versión. La función de Julián devuelve las categorías en orden alfabético, y el controlador las reordena por id, como pide el contrato.

#### 3.4.3 Reportes

| Método y ruta | Quién | Responde |
|---|---|---|
| `POST /reportes` | `usuario` | `201` con el reporte, en Reportado |
| `GET /reportes` | Con sesión | `200` con la lista, con filtros y páginas |
| `GET /reportes/resumen` | Con sesión | `200` con cuántos hay en cada estado |
| `GET /reportes/:id` | El creador o un operador | `200` con el reporte |
| `PUT /reportes/:id` | El creador, solo en Reportado | `200` con el reporte editado |
| `PATCH /reportes/:id/cancelar` | El creador, solo en Reportado | `200` con el reporte cancelado |

Un reporte tiene título (hasta 200 caracteres), descripción (hasta 2000), categoría, una ubicación escrita obligatoria y coordenadas opcionales. La ubicación escrita va siempre porque dentro de los edificios el GPS falla seguido y la persona puede negar el permiso (es una decisión del modelo de Julián). La columna de la descripción en la BD admite mucho más, el límite de 2000 caracteres lo pone la API para que nadie mande textos enormes.

**Un solo listado para los dos roles.** Se pudo haber hecho `GET /reportes/mios` para el usuario y `GET /reportes` para el operador, pero la pantalla es la misma y los filtros también. Quedó una sola ruta y el controlador decide según el rol: al usuario le agrega su id como filtro y al operador no. El resumen sigue la misma regla.

**Un reporte ajeno responde `404`, no `403`.** Si un usuario pide el detalle, el historial o las fotos de un reporte de otra persona, recibe lo mismo que si no existiera. Un `403` le confirmaría que ese id existe y que es de alguien más, y probando ids podría saber cuántos reportes hay.

**Los cancelados no desaparecen.** La lista no los trae por defecto, pero se piden con `?cancelados=true`. Sin ese filtro, un reporte cancelado sería imposible de volver a abrir desde la app, porque la app solo llega al detalle desde la lista.

**La lista va por páginas.** Con `limite` (hasta 100), `desde` y `orden` (`creacion` o `actualizacion`) la app pide de 10 en 10. Cuando dos reportes tienen la misma fecha va primero el id más alto, para que al pasar de página no se repita ni se salte ninguno.

**Editar y cancelar solo se puede en Reportado.** En cuanto el operador lo pasa a En análisis, el reporte ya no es del todo del usuario: lo que se está analizando no debería cambiar debajo del operador. La condición va dentro de la consulta de Julián, no en una revisión previa: si el operador lo movió mientras el usuario estaba editando, la edición no se aplica y responde `422 REPORTE_NO_EDITABLE`.

**Una categoría que no existe es un error de validación.** La BD la rechaza por la llave foránea (el error `P2003` de Prisma), y el controlador lo convierte en `400 VALIDACION` con `campos: { "id_categoria": "No existe" }`, como cualquier otro campo inválido, en lugar de dejar que salga como `500`.

#### 3.4.4 Administración: asignar, mover y documentar

| Método y ruta | Quién | Responde |
|---|---|---|
| `PATCH /reportes/:id/asignar` | `operador` | `200` con el reporte ya asignado |
| `PATCH /reportes/:id/estado` | El operador asignado | `200` con el estado nuevo |
| `POST /reportes/:id/acciones` | El operador asignado, en En análisis o En atención | `201` con el renglón del historial |

Se descartó una sola ruta `PATCH /reportes/:id` con campos opcionales para todo. Tomar un reporte, moverlo de estado y anotar una acción tienen permisos, validaciones y renglones de historial distintos, y separados se prueban y se explican uno por uno. Un usuario que llame a cualquiera de estas tres recibe `403`.

**El estado de destino lo manda la app.** Para cambiar de estado había dos opciones: que la app pidiera "el siguiente" o que mandara el estado al que quiere llegar. Se eligió la segunda (#36 a #38, PR #125). Con "el siguiente", un doble clic o una pantalla vieja avanzaban el reporte dos pasos. Mandando el destino, la API lo compara con el estado actual:

| Lo que manda la app | Respuesta |
|---|---|
| El estado siguiente | `200`: cambia el estado y escribe el historial |
| El mismo estado en el que ya está | `409 ESTADO_DESACTUALIZADO`: alguien ya lo movió ahí, la app recarga |
| Uno que se salta un paso, uno anterior, o el reporte ya está Resuelto | `422 TRANSICION_INVALIDA` |
| Resuelto sin ninguna foto de la atención | `422 FALTA_EVIDENCIA_ATENCION` |

El orden de los estados no se escribe en el código: cada estado tiene su `orden_estado` en la BD (1 a 4), y la regla es una sola comparación, "el orden nuevo es el actual más uno". La foto de la atención solo se revisa cuando el destino es Resuelto, para no hacer esa consulta en los otros cambios.

**Dos operadores, un reporte.** Si dos operadores toman el mismo reporte al mismo tiempo, no se usa un bloqueo: la consulta de Julián solo asigna si el reporte sigue sin operador (`WHERE id_operador IS NULL`) y devuelve cuántas filas cambió. Si cambió cero, otro llegó primero y la API responde `409 REPORTE_YA_ASIGNADO`. El cambio de estado funciona igual, con el estado actual como condición. Es lo que hace que la sección 4.4 del PDF se cumpla: dos dispositivos que actúan al mismo tiempo nunca dejan el reporte en un estado que ninguno de los dos vio.

**Las acciones correctivas no mueven el estado.** Son notas del operador ("se colocó una rampa temporal") que se guardan en el historial con el tipo `accion_correctiva`. Solo se aceptan en En análisis y En atención, que es cuando el operador está trabajando en el reporte.

#### 3.4.5 Evidencias

| Método y ruta | Quién | Responde |
|---|---|---|
| `POST /reportes/:id/evidencias` | El creador en Reportado, o el operador asignado en En análisis o En atención | `201` con la foto |
| `GET /reportes/:id/evidencias` | El creador o un operador | `200` con las fotos de los dos tipos |
| `GET /uploads/<archivo>` | Público | La imagen, con caché de 30 días |

El reporte se crea primero en JSON y las fotos se suben después, una por petición (#45, PR #126). Así un solo endpoint de subida sirve para los dos roles, y si una foto falla no se pierde el reporte completo.

**El tipo lo decide el servidor.** La app no dice si la foto es del reporte o de la atención: si la sube el creador es `reporte`, y si la sube el operador asignado es `atencion`. Si la app lo mandara, un usuario podría subir una "foto de la atención" y su reporte quedaría listo para marcarse como Resuelto.

**La foto se revisa antes de escribirla.** Multer la recibe en memoria y el controlador revisa, en este orden, los permisos, el estado del reporte, que sea JPEG, el tope de fotos y el espacio en disco. Solo si todo pasa se escribe el archivo, y si después falla la BD se borra, para que no quede una foto sin registro. Que sea JPEG se revisa por sus primeros bytes (`FF D8 FF`) y no por la extensión: un PNG renombrado a `.jpg` responde `415 TIPO_ARCHIVO_INVALIDO`.

**El nombre lo pone el servidor.** El nombre original se descarta y se genera un UUID (`/uploads/3f2b8c1e-....jpg`). Eso evita nombres maliciosos como `../../archivo`, y como el UUID no se puede adivinar, la carpeta puede ser pública: nadie llega a una foto sin su enlace, y el enlace solo lo reciben quienes pueden ver el reporte. Como el nombre nunca se repite, el teléfono la guarda en caché 30 días sin volver a pedirla.

**Límites para que nadie llene el disco** (#130). Al revisar la seguridad de las fotos se vio que un usuario podía subir fotos sin fin y llenar el disco del servidor, y con él la BD. Se agregaron cuatro frenos:

| Límite | Respuesta |
|---|---|
| 5 MB por foto (Caddy corta a los 6 MB, con lo que agrega el formulario) | `413 ARCHIVO_DEMASIADO_GRANDE` |
| 5 fotos de cada tipo por reporte | `422 LIMITE_FOTOS` |
| 30 subidas por hora por usuario, contando también las que fallan | `429 DEMASIADAS_SUBIDAS` |
| Siempre quedan libres 1 GB en el disco | `507 SIN_ESPACIO` |

El tamaño, las subidas por hora y el espacio libre salen del `.env` (`MAX_UPLOAD_MB`, `MAX_SUBIDAS_HORA`, `MIN_DISCO_LIBRE_MB`), así que se ajustan en el servidor sin publicar otra versión.

#### 3.4.6 Historial

| Método y ruta | Quién | Responde |
|---|---|---|
| `GET /reportes/:id/historial` | El creador o un operador | `200` con los movimientos, del más viejo al más nuevo |

Cada renglón dice quién hizo el movimiento, cuándo y de qué tipo fue: `creacion`, `edicion`, `asignacion`, `cambio_estado`, `accion_correctiva` o `cancelacion`. Los cambios de estado traen el estado anterior y el nuevo. El historial no se escribe desde esta ruta ni desde el controlador: lo escribe la misma función de Julián que hace el cambio, en la misma transacción, así que no puede existir un cambio sin su renglón ni un renglón sin su cambio. Una petición rechazada no deja nada: en la prueba 9.5 (#66, PR #138) se revisó directamente en la BD que los intentos de saltarse un estado o de resolver sin foto no aparecieran en el historial.

### 3.5 Permisos

| Operación | `usuario` | `operador` |
|---|---|---|
| Crear un reporte | Sí | No (`403`) |
| Ver la lista, el resumen y el detalle | Solo los suyos (`404` en los ajenos) | Todos |
| Editar o cancelar | Solo los suyos, en Reportado | No (`403`) |
| Subir fotos | A los suyos, en Reportado (tipo `reporte`) | Al asignado, en En análisis o En atención (tipo `atencion`) |
| Tomar un reporte | No (`403`) | Sí, si nadie lo tomó (`409` si otro llegó primero) |
| Cambiar el estado o anotar una acción | No (`403`) | Solo el asignado (`403` si es otro operador) |
| Ver el historial y las fotos | De los suyos | De todos |

Todas las cuentas que se crean con el registro nacen como `usuario`, el único operador lo crea la semilla, así que nadie puede volverse operador desde la app. El rol no se toma del token sino de la BD en cada petición: si se le cambiara el rol a alguien, el cambio vale desde su siguiente petición, sin esperar a que venza su token.

### 3.6 Validación

La validación de formato es el middleware de Julián (#34): cada ruta tiene su esquema, con los mismos límites que las columnas de la BD, y una petición que no pasa responde `400 VALIDACION` con el problema de cada campo. Las reglas que dependen del estado de los datos (si el reporte es de esta persona, en qué estado está, si ya tiene foto de la atención) las revisa el controlador, porque para saberlas hay que consultar la BD.

Del lado de la API se agregaron dos cosas. Los esquemas del correo: el código se valida como texto de 6 dígitos y no como número, porque `042817` como número perdería el cero. Y los errores que causa la propia petición, que al principio salían como `500` (#53, PR #109): un JSON mal escrito, un cuerpo de más de 20 KB, un `charset` que no es UTF-8 o un cuerpo comprimido dañado. Todos responden ahora `400 VALIDACION` con un mensaje claro, como "El cuerpo debe estar en UTF-8". Antes la app creía que el servidor había fallado y los registros del servidor se llenaban de errores falsos.

### 3.7 Lo que nunca se responde

- **Ningún error muestra detalles internos.** Una falla no esperada responde `500 ERROR_INTERNO`, "Ocurrió un error en el servidor", y el error completo, con su traza, queda solo en la consola del servidor. Solo se confía en el código `4xx` de un error si trae la marca `expose` que ponen Express y su lector de JSON, un error con un `4xx` puesto por accidente sale como `500` y queda registrado.
- **`campos` solo habla del formato** ("Formato inválido", "Es obligatorio"), nunca de lo que hay en la BD ("Este correo no existe").
- **La API no dice en qué está hecha.** Se quitó `X-Powered-By: Express`, que le dice a un atacante qué buscar.
- **Todas las respuestas llevan `X-Content-Type-Options: nosniff`.** Así el navegador usa el tipo que manda el servidor y no adivina por el contenido: una "foto" con código HTML adentro nunca se abre como página.

### 3.8 Cómo se probó

**Pruebas automáticas.** El backend tiene 719 pruebas en 36 archivos, con Vitest y supertest, y todas pasan (`npm test` en `backend/`). Las de las rutas y los controladores son de Harim (`rutas-auth`, `rutas-reportes`, `rutas-evidencias`, `rutas-catalogos`, `app`, `errores`, `correo` y `registro-pendiente`), las de los middlewares y la capa de datos, de Julián. Cada PR del backend se mergeó con todas las pruebas pasando, y antes de aprobar un PR del otro se corrían las del otro con `main` junto.

**Postman.** La colección `docs/postman/waypoint-api.postman_collection.json` tiene 142 peticiones en siete carpetas: seis, una por grupo de rutas, con los casos buenos y los errores de cada ruta, y la de pruebas. La carpeta `Pruebas` (#52, PR #144) tiene 29 peticiones con revisiones automáticas (`pm.test`) para los permisos, las transiciones de estado y la regla de la foto, y se corre completa con el Runner de Postman (clic derecho en `Pruebas`, Run folder). Las cuentas que usa van en variables de la colección sin compartir, para que no se exporten con contraseñas.

**La prueba 9.5 del PDF.** Su parte de punta a punta contra la BD real (#66, PR #138) recorrió un reporte nuevo por los cuatro estados y comprobó que saltarse o retroceder un estado da `422 TRANSICION_INVALIDA`, que resolver sin foto da `422 FALTA_EVIDENCIA_ATENCION` y que ninguno de esos rechazos quedó en el historial. El detalle está en `docs/pruebas/9.5-validaciones.md`.

### 3.9 Lo que salió mal en el camino

| Qué pasó | Por qué | Cómo se arregló |
|---|---|---|
| Un charset que no era UTF-8 o un cuerpo comprimido dañado respondían `500` | Express marca esos errores con un `4xx`, pero el manejador solo conocía el JSON mal escrito | El manejador reconoce cada uno y responde `400 VALIDACION` con su mensaje (#53) |
| Una URL mal escrita, como `/reportes/%`, respondía `500` | Express no la puede decodificar y la marca con `400` pero sin `expose` | `errores.ts` la responde como `400 VALIDACION`, "La URL no es válida". Cubre también las rutas de evidencias, historial y administración, que cuelgan del mismo `:id` (#30) |
| Un operador volvía a tomar un reporte que ya era suyo pero que el usuario había cancelado, y recibía `200` | La respuesta de "ya es tuyo, no hay nada que cambiar" no revisaba si el reporte estaba cancelado | Se revisa primero si está cancelado o Resuelto y responde `422`. Salió al volver a revisar la rama del #125 antes de pedir la revisión |
| El primer PR de catálogos (#118) se cerró solo | Se borró su rama base con `git push --delete`, y GitHub cierra los PRs que dependen de esa rama | Se reabrió y se le cambió la base a `main`. Desde entonces las ramas base se borran desde la web, que sí les cambia la base a los PRs que dependen de ellas |
| Desplegar la verificación del correo sola iba a romper el registro de la app | El registro dejó de responder con un token (ahora es `202` sin token) y la app esperaba uno | No se desplegó hasta que se mergeó también la pantalla del código de Santos (#143) |
| El correo llegaba a no deseado | El registro `_dmarc` no estaba publicado en Hostinger | Se agregó con `p=reject`. Lo que falta con Outlook y la UAA está en la sección 4.2 |

## 4. Lo que quedó fuera y los límites conocidos

### 4.1 El login se limita por correo, no por dirección IP

La forma más común de frenar a quien prueba contraseñas es limitar los intentos por dirección IP. Se descartó por cómo se va a usar Waypoint: en la universidad todos los teléfonos y computadoras conectados a la red salen a internet por la misma IP pública. Con un límite de 5 intentos por IP, cinco estudiantes que se equivocaran de contraseña en la misma hora dejarían sin poder entrar a todo el campus durante 15 minutos.

Por eso el límite quedó por correo (sección 3.4.1), y eso tiene dos huecos que se conocen y no se cerraron:

- **No frena a quien prueba una contraseña común contra muchos correos.** Cada correo tiene su propio contador, así que alguien con una lista de correos puede probar la misma contraseña en todos sin llegar a 5 en ninguno.
- **Cualquiera puede bloquear la entrada de otra persona por 15 minutos.** Basta con fallar 5 veces con su correo. No le da acceso a la cuenta, pero sí le impide entrar a su dueño mientras dura la ventana.

Lo que faltaría es un segundo límite por IP, mucho más alto que el del correo (por ejemplo, cientos de intentos por hora), para que no toque a un salón completo pero sí frene a un solo equipo que prueba miles de combinaciones. Ese límite va mejor en el proxy que en la API, porque corta la petición antes de que llegue a Node. Cuando se planeó, el proxy iba a ser Nginx (#47), con Caddy no viene incluido en la versión estándar, y habría que compilarlo con un módulo aparte, así que se dejó para después.

### 4.2 El correo no llega bien a Outlook ni a la UAA

En la prueba en producción (3 de diciembre) el código llegó a la bandeja de Gmail, pero a `outlook.com` llegó a no deseado y al correo institucional de la UAA no llegó, aunque Resend marcó los tres como entregados. Ese mismo día se encontró que el registro `_dmarc` no estaba publicado en Hostinger y se agregó, pero las pruebas de Outlook y de la UAA fueron antes y no se repitieron.

Lo más probable es que Microsoft, que maneja tanto `outlook.com` como el correo de la UAA, desconfíe de un dominio recién creado, y que la UAA lo retenga en una cuarentena que solo ve su área de sistemas. No se pudo confirmar, porque rastrear el mensaje dentro de Microsoft 365 solo lo puede hacer un administrador de la universidad. Se decidió dejarlo así para esta entrega: quien se registre con un correo de Gmail recibe el código sin problema, y con Outlook lo encuentra en no deseado. El caso de la UAA es el que más pesa, porque es justo el correo que tendría un estudiante, y queda como pendiente pedirle a sistemas de la universidad que permita el dominio. El detalle de lo que se probó está en `docs/correo.md`.

### 4.3 La web no podía leer `Retry-After`

Cuando la API responde `429`, manda en el encabezado `Retry-After` cuántos segundos faltan para poder intentar otra vez. La pantalla del código del correo los usa para el reloj de "pedir otro código", y en iPhone y macOS funcionaba desde el principio. En la web no, porque la web y la API están en dominios distintos y el navegador, por las reglas de CORS, solo deja que la página lea unos cuantos encabezados de la respuesta. `Retry-After` no está entre ellos, así que la web recibía el `429` pero no los segundos. Santos lo había resuelto por su lado en la pantalla del código: si no llegan los segundos, la web espera 60, lo mismo que hay entre un código y otro. En el login la app no usa los segundos en ninguna plataforma: muestra el mensaje "Demasiados intentos fallidos. Espera unos minutos e intenta de nuevo".

Se arregló en la API y no en el contrato: se agregó `exposedHeaders: ['Retry-After']` a la configuración de `cors` en `app.ts`, que le dice al navegador que ese encabezado sí se puede leer, y una prueba que lo revisa (PR #148). Llega al servidor con el despliegue de la versión final.

### 4.4 Otros pendientes

| Pendiente | Qué pasa hoy | Qué falta |
|---|---|---|
| Cerrar las demás sesiones al cambiar la contraseña | Si alguien cambia su contraseña porque cree que alguien más la conoce, las sesiones que ya estaban abiertas en otros dispositivos siguen sirviendo hasta que vencen (8 horas) | Julián ya hizo la función (`cerrarOtrasSesiones`), falta llamarla desde `PUT /auth/usuario` |
| Revisar `JWT_SECRET` al arrancar | Si falta el secreto o es muy corto, la API arranca igual y falla hasta la primera petición que usa un token | Leerlo en `server.ts`, junto a la prueba de la BD, para que no arranque sin él |
| Los datos de ubicación dentro de las fotos (EXIF) | Las fotos son públicas por su UUID. Si una trajera las coordenadas del GPS en sus datos internos, quien tenga el enlace las vería | Comprobar si la conversión a JPEG que hace la app elimina esos datos y, si no, quitarlos en el servidor antes de guardar la foto |
| Respaldos automáticos de la BD | Los respaldos de la BD y de las fotos se sacan a mano antes de un cambio riesgoso | Una tarea programada (`cron`) con `mysqldump` en el servidor |
| Un límite de login por IP | Ver la sección 4.1 | Un módulo de límite para Caddy, o hacerlo en la API con un umbral alto |

