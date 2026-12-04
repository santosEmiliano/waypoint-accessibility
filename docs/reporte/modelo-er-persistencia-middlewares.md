# Reporte técnico: modelo entidad-relación, persistencia y middlewares

Secciones de Julián para el reporte técnico (issue #68). Santos las une con las demás en el documento final. Explican qué se decidió y por qué; el detalle de cada función y cada restricción está en los documentos que se citan al final de cada parte.

## 1. Modelo entidad-relación

### 1.1 Diagrama

![Diagrama entidad-relación](../../database/modelo_er.png)

El modelo se hizo en MySQL Workbench (`database/waypoint.mwb`). Tiene 7 tablas y 11 llaves foráneas. Las cinco entidades que pide el proyecto son usuarios, reportes, categorías, evidencias e historial; `roles` y `estados` son catálogos que se agregaron para las reglas del sistema.

| Tabla | Guarda | Relaciones |
|---|---|---|
| `roles` | Los dos roles: `usuario` y `operador` | Un rol tiene muchos usuarios |
| `usuarios` | Las cuentas: nombre, correo único y el hash de la contraseña | Crea reportes, los atiende como operador, sube evidencias y hace movimientos en el historial |
| `categorias` | Los tipos de barrera (rampa, elevador, señalización…) | Una categoría tiene muchos reportes |
| `estados` | Reportado, En análisis, En atención y Resuelto, con su posición (1 a 4) | El estado actual de cada reporte, y el anterior y el nuevo de cada cambio en el historial |
| `reportes` | Cada barrera reportada: título, descripción, ubicación, coordenadas, estado, operador asignado y si se canceló | Pertenece a un usuario, a una categoría y a un estado; puede tener un operador |
| `evidencias` | Las fotografías: las del reporte y las de la atención | Pertenecen a un reporte y a quien las subió |
| `historial` | Cada movimiento de un reporte: creación, edición, asignación, cambio de estado, acción correctiva y cancelación | Pertenece a un reporte y a quien hizo el movimiento; los cambios de estado apuntan a dos estados |

### 1.2 Decisiones de diseño

**Una sola tabla de usuarios con un rol.** Se pensó en dos tablas (operadores e informantes), pero las dos inician sesión igual y el correo debe ser único en todo el sistema. Con una tabla hay un solo login, una sola llave `id_usuario` en evidencias e historial, y el permiso se decide con `id_rol`.

**Roles, categorías y estados como tablas catálogo, no como `ENUM`.** Así los menús y filtros de la app salen de la BD (`GET /categorias`, `GET /estados`), los nombres no se escriben de formas distintas ("Rampa" y "rampas") y agregar una categoría es insertar una fila, no cambiar la estructura de la tabla. Los datos iniciales los carga la semilla.

**El orden de los estados vive en la columna `orden_estado`.** La regla del sistema dice que un reporte avanza un paso a la vez. Con `orden_estado` (1 a 4, único) la API valida cualquier transición con una sola condición: `orden nuevo = orden actual + 1`. No hace falta una lista de transiciones permitidas, y la regla sigue funcionando aunque cambien los nombres. No se usa `id_estado` como orden porque el id lo genera MySQL y no debe tener significado; por lo mismo, `reportes.id_estado` no tiene valor por defecto y al crear un reporte se busca el estado con `orden_estado = 1`.

**Coordenadas opcionales y ubicación en texto obligatoria.** Dentro de los edificios el GPS falla, y el usuario puede negar el permiso de ubicación. Por eso `latitud_reporte` y `longitud_reporte` aceptan `NULL`, pero `ubicacion_reporte` ("Edificio 1, planta baja, junto a la escalera") siempre va. Las coordenadas son `DECIMAL(9,6)`: precisión de unos 10 cm, sin los errores de redondeo de `FLOAT`.

**El operador asignado es una columna del reporte.** `id_operador` es `NULL` mientras nadie toma el reporte. Esto permite asignar sin que dos operadores choquen: el `UPDATE` solo afecta la fila si `id_operador` sigue en `NULL` (sección 2.4).

**Las evidencias guardan solo la ruta del archivo.** La imagen va en la carpeta `uploads/` del servidor (en producción, un volumen de Docker) y la BD guarda la ruta (`ruta_evidencia`, única, por ejemplo `/uploads/<uuid>.jpg`). Meter las imágenes en la BD la haría crecer y volvería lenta cada consulta y cada respaldo. El nombre lo genera el servidor (un UUID), nunca el que manda la app, para evitar que alguien escriba fuera de la carpeta con un nombre como `../../archivo`. `tipo_evidencia` distingue la foto del reporte (`reporte`) de la foto de la atención (`atencion`), que es la que exige la regla para pasar a Resuelto.

**Un solo historial, de solo inserción.** Todos los movimientos de un reporte van en `historial`, con `tipo_historial` para distinguirlos. Las acciones correctivas también van aquí y no en una tabla propia: así la línea de tiempo completa de un reporte sale con una sola consulta. El historial no tiene columna de actualización porque nunca se modifica.

**Nada se borra.** Un reporte se cancela (`cancelado_reporte = 1`), no se elimina, y todas las llaves foráneas son `ON DELETE RESTRICT`: la BD no deja borrar un usuario con reportes ni un estado que ya aparece en el historial. Así el historial nunca se queda apuntando a algo que no existe. Las evidencias tampoco se borran; lo acordó el equipo en la reunión del contrato de la API.

**La razón de cancelación vive solo en `reportes`.** Es opcional (`razon_cancelacion_reporte`, `NULL` si no se escribe). No se copia al historial para no tener el mismo dato en dos lugares: el movimiento `cancelacion` deja su descripción en `NULL`.

**Convenciones de nombres.** Tablas y columnas en español, en `snake_case` y sin acentos, con el nombre de la tabla al final (`nombre_usuario`, `titulo_reporte`). Así una columna no se confunde con la de otra tabla en una consulta con varias uniones. El JSON de la API usa los mismos nombres, para que la app, la API y la BD hablen igual.

**Lo que se descartó:**
- Registrar en el historial el alta de usuarios: no es un movimiento de un reporte, y `creacion_usuario` ya guarda la fecha.
- Borrar las evidencias (al principio se planeó un borrado físico): el equipo prefirió conservarlas para la auditoría.
- Guardar el rol dentro del token: se lee de la BD en cada petición (sección 3.2).

### 1.3 Integridad en la propia BD

La BD rechaza datos inconsistentes aunque alguien se salte la API (por ejemplo, desde Workbench):

- **11 llaves foráneas**, todas `ON DELETE RESTRICT`, cada una con su índice.
- **Valores únicos:** el correo (sin distinguir mayúsculas pero sí acentos: `ANA@x.com` y `ana@x.com` son el mismo, `josé@x.com` y `jose@x.com` no), la ruta de cada evidencia, los nombres de los catálogos y la posición de cada estado.
- **13 restricciones `CHECK`:** coordenadas dentro de rango y siempre las dos juntas, textos que no queden vacíos o con solo espacios en blanco de cualquier tipo (también tabuladores y saltos de línea), razón de cancelación solo si el reporte está cancelado, los estados correctos en cada tipo de movimiento del historial (una creación lleva solo el estado nuevo; un cambio de estado lleva los dos y distintos) y acciones correctivas siempre con descripción.

Un `CHECK` solo ve la fila que se guarda: no puede consultar otra tabla. Las reglas que cruzan tablas quedan en el código, en un lugar fijo:

| Regla | Dónde se revisa |
|---|---|
| El estado avanza un paso a la vez | La API, antes de llamar a `cambiarEstadoReporte` |
| No se pasa a Resuelto sin una foto de `atencion` | La API, con `contarEvidenciasPorTipo` |
| Solo el dueño cancela, y solo mientras está en Reportado | `cancelarReporte`, con las condiciones dentro del `UPDATE` |
| Un reporte cancelado no se asigna ni cambia de estado | `asignarReporte` y `cambiarEstadoReporte` |

Se descartaron los triggers para estas reglas: complican las migraciones (MySQL pide permisos extra al usuario que migra cuando el binlog está activo) y esconden la lógica en un lugar que el equipo no revisa.

Detalle: `database/README.md` y `docs/restricciones-bd.md`.

## 2. Persistencia en el servidor

Esta sección trata de dónde y cómo se guardan los datos en el servidor. La persistencia local de la app (sin conexión) es parte de Santos.

### 2.1 Tecnologías elegidas

| Pieza | Elección | Por qué |
|---|---|---|
| Base de datos | MySQL 8.4 LTS | Relacional, con llaves foráneas, transacciones y `CHECK`. Es la que el equipo conoce y la versión con soporte largo |
| Acceso a datos | Prisma 7.10.1, con el adaptador `mariadb` | Consultas parametrizadas siempre, tipos de TypeScript generados del esquema y migraciones versionadas. Se fijó la versión exacta porque `npm` instalaba una versión de prueba de Prisma 8 |
| Sesiones y límites | Redis 7.4 | Guarda lo que puede vencer solo: las sesiones activas (sección 3.2), los registros que esperan el código del correo y los contadores de los límites de intentos de login y de subida de fotos. Si se pierde, nadie pierde datos: solo vuelven a iniciar sesión |
| Entorno | Docker Compose | Los tres levantan la misma BD con un comando, sin instalar MySQL en Windows ni chocar con otro MySQL instalado. En el servidor, el mismo archivo levanta también el backend y Caddy |

### 2.2 El esquema versionado

El esquema lo crean las **migraciones de Prisma** (`backend/prisma/migrations/`), no un script corrido a mano:

- `esquema_inicial`: las 7 tablas, las llaves, los valores únicos y los primeros 3 `CHECK`.
- `revision_restricciones`: los otros 10 `CHECK`, que salieron de revisar qué datos inconsistentes todavía aceptaba la BD.
- `correo_y_textos`: dos huecos que encontró la revisión final. El correo no distinguía acentos (`josé@x.com` y `jose@x.com` eran el mismo, así que uno podía entrar a la cuenta del otro), y los `CHECK` de textos aceptaban un texto de puros tabuladores o saltos de línea, porque `TRIM` de MySQL solo quita espacios.

Con migraciones, cada cambio del esquema queda en el historial de Git, y la BD de cada integrante se pone al día con `npm run db:deploy`. En el servidor no hace falta correrlas: el contenedor del backend las aplica antes de arrancar. Prisma no sabe declarar `CHECK`, así que se escriben a mano al final de cada `migration.sql`. Para leer el esquema completo de corrido, o crear la BD sin Node, está `database/waypoint.sql`, que se comprobó idéntico a la BD que dejan las migraciones.

**La semilla** (`npm run db:seed`) carga los roles, las categorías, los 4 estados y un operador de prueba. Es idempotente: se puede correr las veces que sea sin duplicar nada, y si el operador ya existe no le cambia la contraseña. El correo y la contraseña del operador salen del `.env`, no del código.

### 2.3 La capa de acceso a datos

La API no escribe consultas: llama a las funciones de `backend/src/db/` (usuarios, reportes, categorías, historial y evidencias), documentadas en `docs/db-functions.md` con lo que reciben, lo que devuelven y los errores que lanzan. Así las reglas de la BD viven en un solo lugar, y Harim pudo programar las rutas sin conocer el esquema a fondo.

**Cada cambio y su historial se guardan juntos.** Crear, editar, cancelar, asignar, cambiar de estado y registrar una acción correctiva escriben su movimiento en `historial` dentro de la misma transacción (`prisma.$transaction`): o se guardan los dos o ninguno. Si el historial falla, el cambio se deshace. Así nunca hay un reporte que cambió de estado sin registro de quién lo hizo.

### 2.4 Cambios simultáneos

Dos personas pueden actuar sobre el mismo reporte al mismo tiempo. En lugar de leer el reporte, revisar y luego escribir (entre la lectura y la escritura otro puede cambiarlo), **las condiciones van dentro del propio `UPDATE`**, que MySQL ejecuta de forma atómica:

| Operación | Condición del `UPDATE` | Si otro llegó primero |
|---|---|---|
| Asignar | `id_operador IS NULL`, no cancelado y no Resuelto | Afecta 0 filas; la API responde `409` |
| Cambiar de estado | El estado sigue siendo el que vio el operador | Afecta 0 filas; la API responde `409 ESTADO_DESACTUALIZADO` y no se pisa el cambio del otro |
| Cancelar o editar | Es del usuario, no está cancelado y sigue en Reportado | No se cancela ni se edita un reporte que un operador acaba de mover |
| Acción correctiva | Es el operador asignado, no está cancelado y está en En análisis o En atención | No queda una acción en un reporte que otro acaba de resolver o cancelar |

Las funciones devuelven cuántas filas cambiaron, y la API decide la respuesta.

**Otros detalles de las consultas:**
- **Búsqueda por texto:** Prisma no escapa los comodines de `LIKE`, así que buscar `%` devolvía todos los reportes. Se escapan antes de consultar (`escaparLike`).
- **Paginación:** el listado acepta `limite` (máximo 100) y `desde`. Como las fechas se guardan al segundo, dos reportes creados en el mismo segundo podían cambiar de orden entre páginas; se ordena por fecha y luego por id para que el orden sea siempre el mismo.
- **Resumen por estado:** la pantalla principal muestra cuántos reportes hay en cada estado con una sola consulta agrupada (`groupBy`), en vez de pedir la lista completa y contarla en la app. Los estados sin reportes salen con 0.

### 2.5 Docker y el servidor

En desarrollo, `docker compose up -d` levanta MySQL y Redis. En el servidor se usa el mismo archivo más `docker-compose.prod.yml`, que agrega `restart: always`, reduce la memoria de MySQL para que quepa en el servidor de 1 GB y suma el backend y Caddy (la parte de Harim, que da el HTTPS).

| Decisión | Por qué |
|---|---|
| Un droplet de DigitalOcean de 6 USD al mes, el mismo del backend | Se cobra por segundo y el proyecto dura un mes. El backend llega a la BD sin salir del servidor |
| Los datos en volúmenes de Docker | Sobreviven a reiniciar los contenedores y el servidor (es la prueba 9.2) |
| MySQL y Redis escuchan solo en `127.0.0.1` | No se puede llegar a ellos desde internet. El firewall de DigitalOcean solo abre SSH (22), HTTP y HTTPS (80 y 443) y el `ping`. Se comprobó desde fuera que el 3306 y el 6379 no responden |
| El backend llega a la BD por la red interna de Docker | Usa los nombres de los servicios (`mysql`, `redis`), así que la contraseña nunca sale del servidor |
| Las migraciones las aplica el backend al arrancar | Cada migración que se mergea a `main` llega a la BD con el siguiente despliegue, sin que nadie la corra a mano. El túnel SSH queda solo para ver la BD con Workbench |
| Contraseñas solo en el `.env` del servidor | Nunca en el repositorio. Las de producción son distintas a las de desarrollo y se generan al azar |
| 1 GB de memoria de intercambio (swap) | Con MySQL, Redis y el backend en 1 GB de RAM, evita que el sistema mate un proceso |

La conexión desde el backend tiene dos ajustes que salieron de las pruebas: si la BD se cae, una consulta falla en unos 6 segundos en vez de 20 (`acquireTimeout` de 3 s), y el intercambio de llave que pide MySQL 8 solo se permite contra la BD del mismo servidor; contra una BD remota se exige TLS para no exponer la contraseña.

Detalle: `docs/db-functions.md`, `docs/despliegue-bd.md` y `docs/acceso-servidor.md`.

## 3. Middlewares

### 3.1 La cadena de una petición

Cada petición pasa por los middlewares en este orden antes de llegar al controlador:

```
express.json  →  sanitizar  →  autenticar  →  requerirRol  →  validar  →  controlador
 lee el JSON     limpia el     revisa el      revisa el      revisa los
                 texto         token          permiso        campos
```

La subida de fotos agrega dos pasos después de `validar`: el límite de 30 subidas por hora (`limitarSubidas`, en Redis) y la lectura de la imagen (`recibirImagen`, con `multer`, máximo 5 MB). Además, todas las respuestas llevan `X-Content-Type-Options: nosniff`, para que el navegador no trate una foto como si fuera otro tipo de archivo.

El orden importa: primero se pide sesión y luego se revisa el cuerpo, para no revelar a alguien sin sesión qué campos valida cada ruta. Un usuario sin sesión recibe `401`, un usuario sin permiso `403`, y solo quien tiene permiso ve los errores de validación (`400`).

### 3.2 Autenticación

**Contraseñas.** Se guardan con bcrypt de 12 rondas; la BD nunca ve la contraseña real y la API nunca devuelve el hash. Se pide un mínimo de 8 caracteres y un máximo de 72 bytes, porque bcrypt ignora lo que pase de 72 (y una letra con acento ocupa más de un byte). Cuando alguien intenta entrar con un correo que no existe, se compara contra un hash falso para que la respuesta tarde lo mismo y no revele qué correos están registrados.

**Token y sesión.** Al iniciar sesión se firma un JWT (HS256, 8 horas) que solo lleva el id del usuario y el id de la sesión. Cada token tiene una sesión en Redis (`sesion:<id>`) que Redis borra sola cuando el token vence. **Un token solo sirve mientras su sesión exista**: al cerrar sesión se borra y el token deja de funcionar aunque no haya vencido. La sesión guarda el id de su usuario y se compara con el del token, para que el id de una sesión no sirva en un token de otra persona.

| Opción | Problema | Decisión |
|---|---|---|
| JWT sin estado | El logout no puede invalidar el token: sigue sirviendo hasta que vence | Descartada |
| Lista negra de tokens cerrados | Si Redis pierde sus datos, los tokens cerrados vuelven a servir: falla de forma insegura | Descartada |
| **Lista blanca de sesiones activas** | Si Redis pierde sus datos, todos vuelven a iniciar sesión: falla de forma segura | **Elegida** |

**Verificación del correo.** La cuenta no se crea al registrarse, sino cuando la persona escribe el código de 6 dígitos que le llega al correo. Mientras tanto, el registro vive en Redis 10 minutos y la BD no cambia: así solo existen usuarios con un correo real, sin agregar una columna de "verificado" ni cambiar el login. El código se guarda firmado con el secreto del servidor, no tal cual, y la comparación se hace en un solo paso dentro de Redis para que dos peticiones al mismo tiempo no creen dos cuentas.

**El rol no va en el token.** Se lee de la BD en cada petición. Si a alguien le quitan el rol de operador, pierde el acceso al instante, sin esperar a que venza su token. El secreto de firma debe tener al menos 16 caracteres (32 en el servidor, donde además no se acepta el valor de ejemplo del repositorio): si falta o es corto, el servidor se niega a firmar en vez de usar un secreto débil. También se rechazan los tokens con el algoritmo `none`.

### 3.3 Roles

`requerirRol("operador")` (o su atajo `soloOperador`) va después de `autenticar` en las rutas de administración: asignar, cambiar de estado y registrar acciones correctivas. Si alguien lo pone sin `autenticar`, responde `401` y no deja pasar, para que un error al armar una ruta no la deje abierta. En las rutas de un usuario ("mis reportes") el id sale de la sesión, nunca de lo que mande la app: nadie puede ver ni cancelar reportes ajenos cambiando un número.

### 3.4 Validación

Cada ruta declara un **esquema** con sus campos (`backend/src/middlewares/esquemas.ts`) y `validar(esquema)` lo aplica:

- **Junta todos los errores** y responde una sola vez (`400 VALIDACION`, con un mensaje por campo), para que la app marque todos los campos malos de un formulario a la vez.
- **Descarta lo que no está en el esquema.** Si alguien manda `"nombre_rol": "operador"` al registrarse, o `id_estado` al crear un reporte, el campo no llega al controlador.
- **Convierte los tipos:** el `:id` de la URL llega como texto y sale como número. El máximo de cada número es el de su columna, para que un id enorme dé `400` y no un error de la BD.
- **Cuenta los largos como MySQL:** un emoji cuenta como 1 carácter (en JavaScript cuenta como 2), para que el límite de la API coincida con el de la columna.

La validación revisa el **formato**. Lo que necesita la BD (que la categoría exista, que el cambio de estado sea el siguiente) lo revisa la API después.

### 3.5 Sanitización

`sanitizar` limpia el cuerpo de todas las peticiones antes de las rutas: quita etiquetas HTML (para que nadie guarde código que otra pantalla pueda ejecutar), caracteres de control e invisibles (que pueden disfrazar un texto, como `archivo‮gnp.exe`), las llaves `__proto__` y `constructor` (que cambiarían el comportamiento de todos los objetos del servidor) y los JSON con más de 5 niveles. No toca las contraseñas, porque limpiarlas cambiaría la que eligió la persona, ni el carácter invisible que une los emojis compuestos: en una app de accesibilidad, 🧑‍🦽 (persona en silla de ruedas) no debe partirse en dos.

Como corre antes de pedir sesión, la limpieza también tiene que ser rápida con un texto hecho para trabarla. Se repite para atrapar etiquetas escondidas dentro de otras (`<scr<b>ipt>`), pero con un tope de vueltas (sección 5).

**La sanitización no es la defensa contra la inyección SQL.** La defensa es que todas las consultas pasan por Prisma, que manda los valores aparte del SQL: un texto como `'; DROP TABLE reportes; --` se guarda como texto y nunca se ejecuta. Las funciones de Prisma que aceptan SQL armado a mano (`$queryRawUnsafe` y `$executeRawUnsafe`) están prohibidas, y una prueba revisa el código y falla si aparecen.

### 3.6 Si la BD o Redis se caen

| Caso | Respuesta | Por qué |
|---|---|---|
| Redis no responde al revisar la sesión | `500` en unos 2 s como máximo, no `401` | Una caída no debe cerrar la sesión de nadie, y la petición no debe quedarse esperando |
| La BD no responde | `500` en unos 6 s | El detalle va a la consola del servidor, nunca a la respuesta |
| La BD o Redis vuelven | La misma sesión sigue funcionando | No hay que volver a iniciar sesión |

Detalle: `docs/autenticacion.md`, `docs/validacion-sanitizacion.md` y `docs/pruebas-middlewares.md`.

## 4. Pruebas de esta parte

Las pruebas automáticas corren con `npm test` desde `backend/` (vitest y supertest). Las de integración usan la BD real en Docker y se saltan solas si no está levantada.

| Qué se prueba | Archivos |
|---|---|
| Funciones de acceso a datos | `usuarios`, `reportes`, `evidencias`, `historial.integracion`, `evidencias.integracion`, `paginacion.integracion`, `edicion-acciones.integracion` |
| Restricciones de la BD | `restricciones.integracion`: cada `CHECK`, llave y valor único rechaza lo que debe. `correo-textos.integracion`: el correo con acentos y los textos de puros espacios en blanco |
| Autenticación y roles | `auth`, `contrasenas`, `redis`, `sesiones-usuario` (cerrar las demás sesiones de un usuario) |
| Validación y sanitización | `validacion`, `sanitizacion`, `sanitizacion.integracion` (inyección SQL contra la BD real) |
| La cadena completa y las caídas | `cadena-middlewares`, `bd-caida`, `redis`, `redis-caido`, `app` |
| Casos borde de la revisión final | Los archivos `*.revision*`: concurrencia real (doble clic, dos operadores, cancelar contra cambiar de estado), sesiones con Redis real que se cae a la mitad, errores reales de la BD, tokens raros y entradas maliciosas |

Antes de entregar se hizo una revisión completa de esta parte: se corrió toda la suite contra la BD real, se revisó el código buscando fallas y se comparó cada documento con el código. Encontró los problemas de las primeras filas de la sección 5; cada uno quedó con una prueba que fallaba antes de corregirlo.

Las pruebas de la sección 9 del proyecto que tocan esta parte son la 9.2 (persistencia tras reiniciar el servidor) y la 9.5 (validaciones, con Harim); sus resultados se anotan aparte.

## 5. Problemas encontrados y soluciones

| Problema | Causa | Solución |
|---|---|---|
| Un texto de 11 KB, sin iniciar sesión, trababa el servidor unos 17 s (ReDoS) | La búsqueda de comentarios HTML sin cerrar recorría el resto del texto desde cada `<!--`, y la limpieza daba una vuelta por cada etiqueta anidada | Un comentario sin cerrar llega hasta el final del texto (como en el navegador) y la limpieza tiene un tope de 5 vueltas: ahora tarda menos de 1 ms |
| Con Redis apagado, las peticiones con sesión se quedaban colgadas sin responder | El cliente de Redis reintenta conectarse para siempre y guarda los comandos en una cola | La primera conexión se rinde al primer fallo y los comandos fallan al momento sin conexión: responde `500` y se recupera solo cuando Redis vuelve |
| La limpieza partía emojis como 🧑‍🦽 en dos | Quitaba el carácter invisible que une los emojis compuestos | Se conserva cuando está entre dos emojis |
| El id de una sesión servía en un token con otro usuario | Solo se revisaba que la sesión existiera | La sesión se compara con el usuario del token |
| Buscar `%` o `_` devolvía reportes que no coincidían | Prisma no escapa los comodines de `LIKE` | Se escapan antes de consultar (`escaparLike`) y hay una prueba contra la BD real |
| Con la BD caída, cada petición tardaba unos 20 s en fallar | El adaptador espera 10 s por una conexión y Prisma reintenta una vez | `acquireTimeout` de 3 s: ahora falla en unos 6 s |
| MySQL no dejaba crear el `CHECK` del historial | No permite un `CHECK` sobre columnas con `ON UPDATE CASCADE` | Las llaves de estados del historial pasaron a `ON UPDATE RESTRICT`; el id de un estado nunca cambia |
| Dos peticiones al mismo tiempo podían abrir dos conexiones a Redis | Se guardaba el cliente después de conectar, y mientras tanto otra petición creaba otro | Se guarda la promesa de la conexión; si falla, se descarta para reintentar (lo encontró Santos al revisar) |
| La paginación repetía o saltaba reportes | Las fechas se guardan al segundo y dos reportes del mismo segundo no tenían orden fijo | Se ordena por fecha y luego por id |
| Al cargar `waypoint.sql` los `CHECK` con acentos quedaban distintos | El cliente de MySQL leía el archivo en otra codificación | El script empieza con `SET NAMES utf8mb4` |
| `npm install prisma` instalaba una versión de prueba de Prisma 8 | `npm` toma la etiqueta más reciente | Se fijó `7.10.1` en `package.json` |
| `josé@x.com` y `jose@x.com` eran el mismo correo | La collation `utf8mb4_unicode_ci` no distingue acentos | Migración `correo_y_textos`: el correo pasó a `utf8mb4_0900_as_ci`, que sigue sin distinguir mayúsculas pero sí acentos |
| Un título de puros tabuladores o saltos de línea pasaba el `CHECK` | `TRIM` de MySQL solo quita espacios | Los `CHECK` piden al menos un carácter que no sea espacio en blanco de ningún tipo (`REGEXP_LIKE`) |
| En la computadora de un integrante el puerto 3306 ya estaba ocupado | Otro MySQL de otro proyecto | El puerto se cambia con `DB_PORT` en el `.env`, sin tocar `docker-compose.yml` |
