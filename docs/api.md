# API de Waypoint

> **Versión final (issue #58).** Rutas, quién puede usarlas, lo que manda la app, lo que responde la API y sus errores, tal como están en el backend. Empezó como el contrato del #9 y se fue actualizando en cada PR; esta versión se revisó contra el código.

## Flujo

Cómo se usan los endpoints desde que se abre la app hasta que un reporte queda Resuelto. Las líneas punteadas son pasos opcionales. Versión editable en FigJam: [Flujo de endpoints de la API](https://www.figma.com/board/mJlzCNB4CAdCga5UVcq4mk).

```mermaid
flowchart TD
    inicio(["Abre la app"])

    subgraph acceso ["#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;1. Acceso"]
        salud["GET /health"]
        registro["POST /auth/registro (manda un código al correo)"]
        reenviar["POST /auth/reenviar-codigo"]
        verificar["POST /auth/verificar (crea la cuenta)"]
        login["POST /auth/login"]
        sesion["GET /auth/usuario (devuelve el rol)"]
        perfil["PUT /auth/usuario (nombre o contraseña)"]
        salir["POST /auth/logout"]
    end

    subgraph principal ["2. Pantalla principal"]
        catalogos["GET /categorias y GET /estados"]
        resumen["GET /reportes/resumen (cuántos hay en cada estado)"]
        listar["GET /reportes (usuario: los suyos, operador: todos)"]
    end

    rol{"Rol del token"}

    subgraph usuario ["#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;3. Usuario reporta"]
        crear["POST /reportes"]
        fotoReporte["POST /reportes/:id/evidencias (tipo reporte)"]
        editar["PUT /reportes/:id"]
        cancelar["PATCH /reportes/:id/cancelar"]
    end

    subgraph operador ["#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;4. Operador atiende"]
        detalle["GET /reportes/:id"]
        asignar["PATCH /reportes/:id/asignar"]
        yaAsignado{"¿Ya lo tomó otro operador?"}
        conflicto["409: ya está asignado"]
        analisis["PATCH /reportes/:id/estado (En análisis)"]
        atencion["PATCH /reportes/:id/estado (En atención)"]
        acciones["POST /reportes/:id/acciones"]
        fotoAtencion["POST /reportes/:id/evidencias (tipo atencion)"]
        tieneFoto{"¿Tiene foto de atención?"}
        rechazo["422: falta la foto de atención"]
        resuelto["PATCH /reportes/:id/estado (Resuelto)"]
    end

    subgraph seguimiento ["#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;#nbsp;5. Seguimiento (creador u operador)"]
        historial["GET /reportes/:id/historial"]
        verFotos["GET /reportes/:id/evidencias"]
        imagen["GET /uploads/archivo (pública)"]
    end

    inicio --> salud
    salud --> registro
    registro -.-> reenviar
    reenviar -.-> verificar
    registro --> verificar
    salud --> login
    verificar --> sesion
    login --> sesion
    sesion -.-> perfil
    sesion -.-> salir
    sesion --> catalogos --> resumen --> listar --> rol

    rol -->|"usuario"| crear
    crear --> fotoReporte
    fotoReporte -.->|"solo en Reportado"| editar
    fotoReporte -.->|"solo en Reportado"| cancelar

    rol -->|"operador"| detalle
    detalle --> asignar --> yaAsignado
    yaAsignado -->|"Sí"| conflicto
    yaAsignado -->|"No"| analisis
    analisis --> atencion --> acciones --> fotoAtencion --> tieneFoto
    tieneFoto -->|"No"| rechazo
    tieneFoto -->|"Sí"| resuelto

    resuelto --> historial
    historial --> verFotos --> imagen

    classDef neutro fill:#F3F4F6,stroke:#6B7280,color:#111827
    classDef usuarioNodo fill:#DBEAFE,stroke:#2563EB,color:#0F172A
    classDef operadorNodo fill:#FFEDD5,stroke:#EA580C,color:#431407
    classDef seguimientoNodo fill:#DCFCE7,stroke:#16A34A,color:#052E16
    classDef decision fill:#FEF3C7,stroke:#D97706,color:#451A03
    classDef error fill:#FEE2E2,stroke:#DC2626,color:#450A0A
    classDef exito fill:#BBF7D0,stroke:#15803D,color:#052E16

    class inicio,salud,registro,verificar,reenviar,login,sesion,perfil,salir,catalogos,resumen,listar neutro
    class crear,fotoReporte,editar,cancelar usuarioNodo
    class detalle,asignar,analisis,atencion,acciones,fotoAtencion operadorNodo
    class historial,verFotos,imagen seguimientoNodo
    class rol,yaAsignado,tieneFoto decision
    class conflicto,rechazo error
    class resuelto exito

    style acceso fill:none,stroke:#6B7280,color:#6B7280
    style principal fill:none,stroke:#6B7280,color:#6B7280
    style usuario fill:none,stroke:#2563EB,color:#2563EB
    style operador fill:none,stroke:#EA580C,color:#EA580C
    style seguimiento fill:none,stroke:#16A34A,color:#16A34A
```

## Roles

| Rol | Quién es |
|---|---|
| `usuario` | Reporta obstáculos y consulta el seguimiento de sus reportes |
| `operador` | Analiza los reportes, cambia su estado, documenta las acciones correctivas y sube la foto de la atención |

Todas las cuentas que se crean con `POST /auth/registro` nacen como `usuario`. Los operadores vienen de la semilla de la BD.

En las tablas, **"creador"** no es un rol: es el usuario que hizo ese reporte. Un usuario no puede ver ni modificar los reportes de otro.

Los permisos se comprueban en el backend en cada ruta. Las rutas que no son públicas piden el token del login en el encabezado `Authorization: Bearer <token>`.

## Estados

`Reportado → En análisis → En atención → Resuelto`

- Solo el operador cambia el estado, un paso a la vez. No hay saltos ni retrocesos.
- Solo el operador asignado al reporte puede cambiar su estado.
- Para pasar a Resuelto debe existir al menos una evidencia de tipo `atencion`.
- Los estados viven en la tabla `estados` con su `orden_estado` (Reportado = 1, En análisis = 2, En atención = 3, Resuelto = 4). Un cambio es válido solo si el orden del estado nuevo es el del actual + 1. El orden nunca se toma del id.
- Un reporte nuevo nace en el estado con orden 1.
- Cada operación sobre un reporte queda en el historial con su tipo: `creacion`, `edicion`, `asignacion`, `cambio_estado`, `accion_correctiva` y `cancelacion`.

## Nombres de los campos

El JSON usa los mismos nombres que las columnas de la BD: snake_case con sufijo (`nombre_usuario`, `descripcion_reporte`, `id_reporte`). Así la API no traduce nombres y lo que devuelve la BD es lo que recibe la app.

`contrasena_usuario` nunca aparece en una respuesta.

El modelo completo está en `database/` y los acuerdos entre la BD y la API en `database/acuerdos-bd-api.md`.

Las fechas se devuelven en formato ISO 8601 (`2026-11-19T18:30:00Z`).

## Autenticación

- El login y la verificación del correo (`POST /auth/verificar`, el último paso del registro) devuelven un **token**. La app lo guarda y lo manda en cada petición protegida:

  ```
  Authorization: Bearer <token>
  ```

- Si el token falta, es inválido o ya venció, cualquier ruta protegida responde `401 NO_AUTENTICADO` y la app regresa al login.
- **Cerrar sesión** invalida el token también en el backend (`POST /auth/logout`), no solo en la app. Así, si alguien interceptó el token, deja de servir en cuanto el usuario cierra sesión. Después la app borra el token guardado.
- La contraseña nunca se devuelve en una respuesta.

El token es un JWT que vence a las 8 horas (`JWT_EXPIRES_IN`). Cada token tiene una sesión en Redis y solo sirve mientras esa sesión exista. Qué lleva dentro, cómo se revisa y cómo se guarda la contraseña (bcrypt) está en `docs/autenticacion.md`.

Reglas de validación de los datos de la cuenta, iguales a los límites de la BD. Las aplica el middleware de validación (#34):

| Campo | Regla |
|---|---|
| `nombre_usuario` | Obligatorio, de 1 a 100 caracteres |
| `correo_usuario` | Obligatorio, formato de correo, hasta 200 caracteres |
| `contrasena_usuario` | Obligatoria, mínimo 8 caracteres y máximo 72 bytes. bcrypt ignora lo que pasa de 72 bytes, y una letra con acento ocupa 2 |
| `codigo` | Obligatorio, texto de 6 dígitos. Como número no se acepta, porque `042817` perdería el cero |

En el login y en `contrasena_actual` la contraseña solo tiene que venir: el mínimo no se aplica, para que un cambio de regla no deje fuera a una cuenta que ya existe.

## Errores

Todas las respuestas de error tienen la misma forma, sin importar el código HTTP. Así la app maneja todos los errores en un solo lugar.

```json
{
  "error": {
    "codigo": "REPORTE_YA_ASIGNADO",
    "mensaje": "Otro operador ya tomó este reporte"
  }
}
```

- `codigo` es fijo y en mayúsculas.
- `mensaje` es texto para mostrar al usuario.

Los errores de validación agregan `campos`, con el problema de cada campo del formulario:

```json
{
  "error": {
    "codigo": "VALIDACION",
    "mensaje": "Hay campos inválidos",
    "campos": {
      "correo_usuario": "Formato inválido",
      "titulo_reporte": "Es obligatorio"
    }
  }
}
```

La app decide que mostrar: puede pintar cada mensaje de `campos` debajo de su campo o mostrar solo el `mensaje` general.

Si la petición no se puede leer (el cuerpo no es un JSON válido, pasa de 20 KB o la URL está mal escrita, como `/reportes/%`), también responde `400 VALIDACION`, con `campos` vacío y el motivo en `mensaje`.

### Reglas de seguridad

- **Ningún error expone detalles** (consultas SQL, trazas, rutas de archivos, o hasta código). Si existe un fallo en el servidor responde siempre igual y el detalle se queda en los logs del servidor:

  ```json
  { "error": { "codigo": "ERROR_INTERNO", "mensaje": "Ocurrió un error en el servidor" } }
  ```

- **Lo que muestra el login** Correo inexistente y contraseña incorrecta dan la misma respuesta, sin `campos`, para no revelar qué informacion se encuentra en la base de datos:

  ```json
  { "error": { "codigo": "CREDENCIALES_INVALIDAS", "mensaje": "Correo o contraseña incorrectos" } }
  ```

- **`campos` solo describe el formato** ("Formato inválido", "Es obligatorio"), nunca el contenido de la BD ("Este correo no existe").
- **El login limita los intentos.** Después de 5 intentos fallidos con el mismo correo en 15 minutos, responde `429 DEMASIADOS_INTENTOS` hasta que pase la ventana, aunque la contraseña sea la correcta. El encabezado `Retry-After` dice cuántos segundos faltan. Un login correcto reinicia el contador.
- **La cuenta se crea hasta que se confirma el correo.** El registro manda un código de 6 dígitos que vence en 10 minutos. Con 5 códigos incorrectos se borra el registro pendiente, y a un mismo correo se le manda como máximo un código cada 60 s y 5 por hora (`429 DEMASIADOS_CODIGOS`, con `Retry-After`). Así nadie crea cuentas con un correo que no es suyo ni usa el registro para llenar de correos la bandeja de otra persona. Los detalles están en `POST /auth/registro`.
- **Las fotos tienen límites para que nadie llene el disco del servidor:** 5 de cada tipo por reporte, 30 subidas por hora por usuario (`MAX_SUBIDAS_HORA`) y un mínimo de espacio libre en el disco (`MIN_DISCO_LIBRE_MB`). Los detalles están en `POST /reportes/:id/evidencias`.
- **Todas las respuestas llevan `X-Content-Type-Options: nosniff`**, para que el navegador use el `Content-Type` que manda el servidor y no adivine el tipo por el contenido. Así una foto de `/uploads` nunca se abre como página aunque traiga código adentro.

### Códigos HTTP

Respuestas correctas:

| Código | Cuándo |
|---|---|
| `200` | La petición salió bien y devuelve datos (consultas, ediciones, cambios de estado, cancelaciones) |
| `201` | Se creó algo nuevo (cuenta, reporte, evidencia, acción correctiva) |
| `202` | Se aceptó, pero falta un paso: el registro y el reenvío mandaron el código, y la cuenta se crea al verificarlo |
| `204` | Se completó sin nada que devolver (cerrar sesión) |

Errores, con su `codigo`:

| HTTP | `codigo` | Cuándo |
|---|---|---|
| `400` | `VALIDACION` | Falta un campo o tiene formato inválido. Es el único que lleva `campos` |
| `401` | `NO_AUTENTICADO` | No hay token, es inválido o ya expiró. La app manda al usuario al login |
| `401` | `CREDENCIALES_INVALIDAS` | Correo o contraseña incorrectos en el login |
| `403` | `SIN_PERMISO` | El rol no puede usar esa ruta (un `usuario` en administración) o el operador no es el asignado al reporte |
| `404` | `NO_ENCONTRADO` | El reporte o la evidencia no existe. Un `usuario` también lo recibe si pide un reporte de otra persona, para no confirmar que existe |
| `404` | `RUTA_NO_ENCONTRADA` | La ruta no existe en la API |
| `409` | `CORREO_REGISTRADO` | El correo del registro ya tiene cuenta |
| `409` | `REPORTE_YA_ASIGNADO` | Otro operador tomó el reporte primero |
| `409` | `ESTADO_DESACTUALIZADO` | Alguien cambió el estado del reporte mientras se pedía el cambio. La app vuelve a consultar el reporte |
| `413` | `ARCHIVO_DEMASIADO_GRANDE` | La foto pasa del tamaño máximo (`MAX_UPLOAD_MB`) |
| `415` | `TIPO_ARCHIVO_INVALIDO` | El archivo no es una imagen JPEG |
| `422` | `CONTRASENA_INCORRECTA` | Al editar el perfil, la contraseña actual no coincide. Es distinto de `401` para que la app no lo confunda con una sesión vencida |
| `422` | `REPORTE_NO_EDITABLE` | El reporte ya no admite ese cambio: editarlo, cancelarlo o subir fotos fuera del estado permitido (ver cada endpoint) |
| `422` | `TRANSICION_INVALIDA` | El cambio de estado se salta un paso, retrocede o el reporte ya está Resuelto |
| `422` | `FALTA_EVIDENCIA_ATENCION` | Se pide Resuelto sin ninguna foto de tipo `atencion` |
| `422` | `LIMITE_FOTOS` | El reporte ya tiene las 5 fotos de ese tipo |
| `422` | `CODIGO_INCORRECTO` | El código del correo no coincide. Trae `intentos_restantes` |
| `422` | `CODIGO_VENCIDO` | El código venció, ya se usó, se acabaron los intentos o no hay registro pendiente. La app regresa al registro |
| `429` | `DEMASIADOS_INTENTOS` | Demasiados intentos de login fallidos seguidos |
| `429` | `DEMASIADAS_SUBIDAS` | El usuario pasó de `MAX_SUBIDAS_HORA` subidas de fotos en una hora |
| `429` | `DEMASIADOS_CODIGOS` | Se pidió otro código antes de 60 s o ya van 5 en la hora a ese correo |
| `500` | `ERROR_INTERNO` | Cualquier falla del servidor o de la BD |
| `503` | `CORREO_NO_ENVIADO` | No se pudo mandar el correo con el código. Se puede intentar de nuevo enseguida |
| `507` | `SIN_ESPACIO` | El disco del servidor se está quedando sin espacio y no acepta más fotos |

La diferencia entre `409` y `422`: el `409` es un choque con otra persona o con datos que ya existen (otro operador llegó primero, el correo ya está registrado); el `422` es una petición bien formada que rompe una regla del sistema (saltarse un estado, resolver sin foto).

## Endpoints

### Acceso

| Método | Ruta | Quién | Para qué | Issue |
|---|---|---|---|---|
| `GET` | `/health` | Público | Comprobar que el servidor responde. La app lo usa para saber si hay conexión | #17 |
| `POST` | `/auth/registro` | Público | Empezar el registro: manda un código al correo. La cuenta todavía no se crea | #24, #140 |
| `POST` | `/auth/verificar` | Público | Crear la cuenta con rol `usuario` con el código que llegó al correo, y entrar | #140 |
| `POST` | `/auth/reenviar-codigo` | Público | Pedir otro código para un registro pendiente | #140 |
| `POST` | `/auth/login` | Público | Iniciar sesión y recibir el token | #24 |
| `GET` | `/auth/usuario` | Autenticado | Datos del usuario de la sesión, incluido su rol. Es la misma ruta para `usuario` y `operador` | #24 |
| `PUT` | `/auth/usuario` | Autenticado | Editar su nombre o su contraseña desde la pantalla de perfil. Para cambiar la contraseña pide la actual. No permite cambiar el rol | #24 |
| `POST` | `/auth/logout` | Público (manda el token si lo tiene) | Cerrar sesión: el token deja de ser válido en el servidor. Responde `204` siempre, aunque el token falte o ya no sirva, así que nunca da `401` | #24 |

### Catálogos

| Método | Ruta | Quién | Para qué | Issue |
|---|---|---|---|---|
| `GET` | `/categorias` | Autenticado | Lista de categorías para el formulario. Solo lectura: las categorías vienen de la semilla de la BD | #31 |
| `GET` | `/estados` | Autenticado | Los 4 estados en orden, para que la app no los tenga fijos en su código (filtros y seguimiento) | #31 |

### Reportes

| Método | Ruta | Quién | Para qué | Issue |
|---|---|---|---|---|
| `POST` | `/reportes` | `usuario` | Crear un reporte con título, categoría, descripción y ubicación. Nace en Reportado | #30 |
| `GET` | `/reportes` | Autenticado | Un solo endpoint: el `usuario` recibe solo los suyos y el `operador` recibe todos. Filtros opcionales: `?id_estado=&id_categoria=&q=&cancelados=`, y por páginas con `?limite=&desde=&orden=` | #30 |
| `GET` | `/reportes/resumen` | Autenticado | Cuántos reportes hay en cada estado, para la pantalla principal. Con los mismos permisos que el listado | #30 |
| `GET` | `/reportes/:id` | Creador u `operador` | Detalle del reporte | #30 |
| `PUT` | `/reportes/:id` | Creador, solo en Reportado | Modificar el reporte. Cuando el operador lo empieza a analizar ya no se puede editar | #30 |
| `PATCH` | `/reportes/:id/cancelar` | Creador, solo en Reportado | Cancelar el reporte, con una razón opcional. No se borra de la BD: solo queda marcado como cancelado | #30 |

### Evidencias

| Método | Ruta | Quién | Para qué | Issue |
|---|---|---|---|---|
| `POST` | `/reportes/:id/evidencias` | Creador u `operador` asignado | Subir una foto. El backend decide el tipo según el rol: `reporte` si la sube el usuario, `atencion` si la sube el operador | #45 |
| `GET` | `/reportes/:id/evidencias` | Creador u `operador` | Fotos del reporte, de los dos tipos | #45 |
| `GET` | `/uploads/<archivo>` | Público | Mostrar la imagen en la app. No es un controlador: es la carpeta de imágenes servida por el servidor | #45 |

El reporte se crea primero (`POST /reportes`, en JSON) y las fotos se suben después, una por petición. Así un solo endpoint de subida sirve para los dos roles.

El nombre del archivo lo genera el servidor (un UUID), nunca se usa el que manda la app, para evitar rutas maliciosas como `../../archivo`. En la BD solo se guarda la ruta.

Una foto subida no se puede borrar: queda como evidencia del reporte, aunque se haya subido por error. Si hace falta, se sube otra.

### Historial

| Método | Ruta | Quién | Para qué | Issue |
|---|---|---|---|---|
| `GET` | `/reportes/:id/historial` | Creador u `operador` | Seguimiento completo: quién hizo cada cambio, cuándo y de qué estado a cuál | #46 |

### Administración (solo `operador`)

| Método | Ruta | Para qué | Issue |
|---|---|---|---|
| `PATCH` | `/reportes/:id/asignar` | El operador toma el reporte. Si otro operador ya lo tomó, responde error | #38 |
| `PATCH` | `/reportes/:id/estado` | Pasar al siguiente estado: la app manda el estado nuevo y la API valida que sea el siguiente y, para Resuelto, que exista la foto de atención | #36, #37, #38 |
| `POST` | `/reportes/:id/acciones` | Registrar una acción correctiva (por ejemplo, "se colocó una rampa temporal"). Se guarda en el historial con tipo `accion_correctiva` y no cambia el estado | #38 |

Se dejan separados a propósito, en lugar de un solo `PATCH /reportes/:id` con campos opcionales: cada uno tiene permisos, validaciones e historial distintos, y así se prueban y se explican por separado.

Un usuario común que llame a estas rutas recibe `403`.

## Detalle de los endpoints

Cada endpoint con lo que manda la app, lo que responde la API y sus errores. Todas las rutas pueden responder además `500 ERROR_INTERNO`, y las protegidas `401 NO_AUTENTICADO`.

### Acceso

#### `GET /health`

Sin cuerpo. Respuesta `200`:

```json
{ "estado": "ok" }
```

#### `POST /auth/registro`

Petición:

```json
{
  "nombre_usuario": "Ana López",
  "correo_usuario": "ana@ejemplo.com",
  "contrasena_usuario": "una-contraseña-segura"
}
```

**La cuenta todavía no se crea.** El registro queda pendiente por 10 minutos y se manda un código de 6 dígitos al correo. La cuenta se crea con `POST /auth/verificar`. Si la persona no lo verifica, el registro pendiente se borra solo y el correo queda libre.

Respuesta `202`. Ya no trae token: la app pasa a la pantalla del código.

```json
{
  "mensaje": "Te mandamos un código a tu correo",
  "correo_usuario": "ana@ejemplo.com",
  "vence_en_segundos": 600,
  "reenviar_en_segundos": 60
}
```

- `vence_en_segundos`: cuánto dura el código.
- `reenviar_en_segundos`: cuánto falta para poder pedir otro con `POST /auth/reenviar-codigo`.

Si la persona se registra otra vez con el mismo correo antes de verificar, vale el último registro: su código nuevo reemplaza al anterior.

Errores:

| Código | Cuándo |
|---|---|
| `400 VALIDACION` | Falta un campo o tiene formato inválido |
| `409 CORREO_REGISTRADO` | El correo ya tiene cuenta. No se manda ningún correo |
| `429 DEMASIADOS_CODIGOS` | Se pidió otro código antes de 60 s o ya van 5 en la hora. El encabezado `Retry-After` dice cuántos segundos faltan |
| `503 CORREO_NO_ENVIADO` | No se pudo mandar el correo. Se puede intentar de nuevo enseguida |

#### `POST /auth/verificar`

Petición, con el código que llegó al correo. El código va como **texto**:

```json
{
  "correo_usuario": "ana@ejemplo.com",
  "codigo": "042817"
}
```

Respuesta `201`. Crea la cuenta y devuelve el token para que la app entre sin pedir el login:

```json
{
  "token": "<token>",
  "usuario": {
    "id_usuario": 5,
    "nombre_usuario": "Ana López",
    "correo_usuario": "ana@ejemplo.com",
    "nombre_rol": "usuario",
    "creacion_usuario": "2026-11-19T18:30:00Z"
  }
}
```

La cuenta siempre nace con rol `usuario`, aunque la petición del registro mande otro. Un código solo sirve una vez.

Si el código no coincide, responde `422` con los intentos que quedan:

```json
{
  "error": {
    "codigo": "CODIGO_INCORRECTO",
    "mensaje": "El código no es correcto",
    "intentos_restantes": 4
  }
}
```

Errores:

| Código | Cuándo |
|---|---|
| `400 VALIDACION` | El correo no es válido o el código no son 6 dígitos |
| `422 CODIGO_INCORRECTO` | El código no coincide. Trae `intentos_restantes` (de 4 a 1) |
| `422 CODIGO_VENCIDO` | El código venció, ya se usó, se acabaron los 5 intentos o no hay registro pendiente. La app regresa al registro |
| `409 CORREO_REGISTRADO` | Alguien creó una cuenta con ese correo mientras el registro estaba pendiente |

#### `POST /auth/reenviar-codigo`

Petición:

```json
{ "correo_usuario": "ana@ejemplo.com" }
```

Respuesta `202`, igual que el registro. Manda un código nuevo con otros 10 minutos, y el anterior deja de servir.

Errores:

| Código | Cuándo |
|---|---|
| `400 VALIDACION` | El correo no es válido |
| `422 CODIGO_VENCIDO` | No hay registro pendiente con ese correo (venció o nunca se registró). La app regresa al registro |
| `429 DEMASIADOS_CODIGOS` | Antes de 60 s desde el último código, o ya van 5 en la hora. Con `Retry-After` |
| `503 CORREO_NO_ENVIADO` | No se pudo mandar el correo |

#### `POST /auth/login`

Petición:

```json
{
  "correo_usuario": "ana@ejemplo.com",
  "contrasena_usuario": "una-contraseña-segura"
}
```

Respuesta `200`: igual que `POST /auth/verificar` (`token` y `usuario`).

Errores: `400 VALIDACION` (falta un campo), `401 CREDENCIALES_INVALIDAS`, `429 DEMASIADOS_INTENTOS`.

#### `GET /auth/usuario`

Sin cuerpo; solo el token. Respuesta `200`:

```json
{
  "usuario": {
    "id_usuario": 5,
    "nombre_usuario": "Ana López",
    "correo_usuario": "ana@ejemplo.com",
    "nombre_rol": "usuario",
    "creacion_usuario": "2026-11-19T18:30:00Z"
  }
}
```

La app usa `nombre_rol` para decidir qué pantallas mostrar.

#### `PUT /auth/usuario`

Petición con al menos uno de los cambios. Para cambiar la contraseña se manda la actual y la nueva:

```json
{
  "nombre_usuario": "Ana María López",
  "contrasena_actual": "una-contraseña-segura",
  "contrasena_nueva": "otra-contraseña-segura"
}
```

Respuesta `200`: el `usuario` actualizado, igual que en `GET /auth/usuario`.

`contrasena_nueva` sigue las mismas reglas que en el registro. El correo y el rol no se pueden cambiar; si la petición los trae, se ignoran.

Errores: `400 VALIDACION`, `422 CONTRASENA_INCORRECTA` (la contraseña actual no coincide).

#### `POST /auth/logout`

Sin cuerpo; solo el token. Respuesta `204` sin contenido.

A partir de ese momento el token responde `401 NO_AUTENTICADO` en cualquier ruta, aunque no haya vencido. Si el token ya no era válido, también responde `204`, para que la app pueda cerrar sesión sin importar el estado del token.

Cerrar sesión borra la sesión del token en Redis; por eso el token deja de servir aunque el JWT no haya vencido.

### Catálogos

#### `GET /categorias`

Sin cuerpo. Respuesta `200`, ordenada por id:

```json
{
  "categorias": [
    { "id_categoria": 1, "nombre_categoria": "Rampas y accesos" },
    { "id_categoria": 2, "nombre_categoria": "Elevadores" }
  ]
}
```

#### `GET /estados`

Sin cuerpo. Respuesta `200`, ordenada por `orden_estado`:

```json
{
  "estados": [
    { "id_estado": 1, "nombre_estado": "Reportado", "orden_estado": 1 },
    { "id_estado": 2, "nombre_estado": "En análisis", "orden_estado": 2 },
    { "id_estado": 3, "nombre_estado": "En atención", "orden_estado": 3 },
    { "id_estado": 4, "nombre_estado": "Resuelto", "orden_estado": 4 }
  ]
}
```

La app usa `orden_estado` para pintar el avance del seguimiento y para saber cuál es el siguiente estado.

### Reportes

#### Cómo se ve un reporte

Todas las rutas de reportes devuelven el reporte con esta forma. La categoría, el estado, el creador y el operador asignado vienen como objetos, para que la app no tenga que pedirlos aparte:

```json
{
  "id_reporte": 7,
  "titulo_reporte": "Rampa rota en el edificio 1",
  "descripcion_reporte": "La rampa de la entrada norte tiene una grieta y una parte hundida.",
  "ubicacion_reporte": "Edificio 1, entrada norte",
  "latitud_reporte": 21.913560,
  "longitud_reporte": -102.315020,
  "cancelado_reporte": false,
  "razon_cancelacion_reporte": null,
  "creacion_reporte": "2026-11-19T18:30:00Z",
  "actualizacion_reporte": "2026-11-19T18:30:00Z",
  "categoria": { "id_categoria": 1, "nombre_categoria": "Rampas y accesos" },
  "estado": { "id_estado": 1, "nombre_estado": "Reportado", "orden_estado": 1 },
  "usuario": { "id_usuario": 5, "nombre_usuario": "Ana López" },
  "operador": null
}
```

- `latitud_reporte` y `longitud_reporte` son `null` si el usuario no dio permiso de ubicación.
- `razon_cancelacion_reporte` es `null` mientras el reporte no está cancelado, o si se canceló sin razón.
- `operador` es `null` mientras nadie toma el reporte; después trae `{ "id_usuario": 12, "nombre_usuario": "..." }`.
- Del creador y del operador solo se devuelve el id y el nombre, nunca el correo.

Reglas de validación de un reporte, iguales a los límites de la BD:

| Campo | Regla |
|---|---|
| `titulo_reporte` | Obligatorio, de 1 a 200 caracteres |
| `descripcion_reporte` | Obligatoria, de 1 a 2000 caracteres. La columna de la BD admite más; el límite lo pone la API para evitar textos enormes |
| `id_categoria` | Obligatorio, una categoría que exista |
| `ubicacion_reporte` | Obligatoria, de 1 a 255 caracteres. Es la que se usa si no hay GPS |
| `latitud_reporte` | Opcional, entre -90 y 90, hasta 6 decimales |
| `longitud_reporte` | Opcional, entre -180 y 180, hasta 6 decimales |

La latitud y la longitud van juntas: o vienen las dos o ninguna.

#### `POST /reportes`

Solo el rol `usuario`. Petición:

```json
{
  "titulo_reporte": "Rampa rota en el edificio 1",
  "descripcion_reporte": "La rampa de la entrada norte tiene una grieta y una parte hundida.",
  "id_categoria": 1,
  "ubicacion_reporte": "Edificio 1, entrada norte",
  "latitud_reporte": 21.913560,
  "longitud_reporte": -102.315020
}
```

Respuesta `201`: `{ "reporte": { ... } }` con la forma de arriba, en estado Reportado y con `operador` en `null`. En la misma operación se escribe el historial de tipo `creacion`.

Las fotos se suben después con `POST /reportes/:id/evidencias`.

Errores: `400 VALIDACION` (también si `id_categoria` no existe: `campos` trae `"id_categoria": "No existe"`), `403 SIN_PERMISO` (un operador intenta crear un reporte).

#### `GET /reportes`

Sin cuerpo. Filtros opcionales en la URL, que se pueden combinar:

| Parámetro | Filtra por |
|---|---|
| `id_estado` | Estado del reporte |
| `id_categoria` | Categoría |
| `q` | Texto que aparezca en el título, la descripción o la ubicación, hasta 100 caracteres |
| `cancelados` | Con `true` devuelve solo los reportes cancelados (por ejemplo, para una pestaña de "Cancelados"). Sin este filtro no se incluyen |

La lista se puede pedir por páginas, para que la app no traiga todos los reportes de un golpe:

| Parámetro | Para qué |
|---|---|
| `limite` | Cuántos devolver, de 1 a 100. Sin él devuelve todos |
| `desde` | Cuántos saltarse, 0 o más. La página `n` (empezando en 0) es `desde = n * limite`. Si pasa del total, responde `{ "reportes": [] }` |
| `orden` | `creacion` (por defecto): los creados más recientemente primero. `actualizacion`: los que cambiaron más recientemente primero (una edición, un cambio de estado o una acción correctiva) |

Con la misma fecha va primero el id más alto, así que al pasar de página no se repite ni se salta ningún reporte. Si mientras tanto se crea o se mueve uno, la lista se recorre y un reporte puede salir repetido o no salir; para evitarlo basta con recargar desde la primera página al volver a la lista.

Ejemplos: `GET /reportes?id_estado=2&q=rampa` y `GET /reportes?limite=10&desde=20&orden=actualizacion`

Respuesta `200`, con los más recientes primero:

```json
{
  "reportes": [
    { "id_reporte": 7, "titulo_reporte": "Rampa rota en el edificio 1" }
  ]
}
```

Cada elemento tiene la forma completa de un reporte; en el ejemplo se recortó. Por defecto no incluye los reportes cancelados; se piden con `?cancelados=true`. El `usuario` solo recibe los suyos y el `operador` recibe todos.

Errores: `400 VALIDACION` (un filtro con formato inválido, un `limite` mayor a 100 o un `orden` que no sea `creacion` ni `actualizacion`).

#### `GET /reportes/resumen`

Para los conteos de la pantalla principal sin traer todos los reportes. Sin cuerpo. Filtros opcionales:

| Parámetro | Filtra por |
|---|---|
| `id_categoria` | Categoría |
| `q` | Texto que aparezca en el título, la descripción o la ubicación, hasta 100 caracteres |

Respuesta `200`: un arreglo con los 4 estados en su orden, aunque alguno esté en 0:

```json
[
  { "id_estado": 1, "total": 2 },
  { "id_estado": 2, "total": 0 },
  { "id_estado": 3, "total": 1 },
  { "id_estado": 4, "total": 0 }
]
```

- No cuenta los reportes cancelados.
- El `usuario` solo cuenta los suyos y el `operador` cuenta todos.
- `id_estado`, `cancelados` y los de la página no aplican aquí: si se mandan, se ignoran.

Errores: `400 VALIDACION` (un filtro con formato inválido).

#### `GET /reportes/:id`

Sin cuerpo. Respuesta `200`: `{ "reporte": { ... } }` con la forma de arriba. Si el reporte está cancelado, se devuelve igual con `cancelado_reporte` en `true`.

Errores: `400 VALIDACION` (el id no es un número, o la URL está mal escrita, como `/reportes/%`: responde `"La URL no es válida"`), `404 NO_ENCONTRADO` (no existe, o es de otro usuario).

#### `PUT /reportes/:id`

Solo el creador, y solo mientras el reporte está en Reportado y no está cancelado. Se manda el reporte completo con los mismos campos y reglas que al crearlo:

```json
{
  "titulo_reporte": "Rampa rota en el edificio 1",
  "descripcion_reporte": "La grieta ya llega a la orilla de la rampa.",
  "id_categoria": 1,
  "ubicacion_reporte": "Edificio 1, entrada norte",
  "latitud_reporte": 21.913560,
  "longitud_reporte": -102.315020
}
```

Respuesta `200`: `{ "reporte": { ... } }` con los cambios. Se escribe el historial de tipo `edicion`.

La actualización lleva la condición del estado en el `WHERE`: si un operador lo pasó a En análisis mientras se editaba, no se aplica y responde `422`.

Errores: `400 VALIDACION` (también si `id_categoria` no existe), `403 SIN_PERMISO` (un operador intenta editar), `404 NO_ENCONTRADO`, `422 REPORTE_NO_EDITABLE`.

#### `PATCH /reportes/:id/cancelar`

Cancela el reporte. Solo el creador, y solo mientras está en Reportado. Puede mandar una razón:

```json
{
  "razon_cancelacion_reporte": "Ya lo repararon antes de que lo revisaran"
}
```

| Campo | Regla |
|---|---|
| `razon_cancelacion_reporte` | Opcional, hasta 2000 caracteres. Sin razón se manda el cuerpo vacío (`{}`) |

Respuesta `200`: `{ "reporte": { ... } }` con `cancelado_reporte` en `true` y la razón, si se mandó.

No se borra de la BD: se marca `cancelado_reporte` en `true`, se guarda la razón si viene y se escribe el historial de tipo `cancelacion`.

Errores: `400 VALIDACION` (la razón pasa de 2000 caracteres), `403 SIN_PERMISO` (un operador intenta cancelar), `404 NO_ENCONTRADO`, `422 REPORTE_NO_EDITABLE` (ya no está en Reportado o ya estaba cancelado).

### Evidencias

#### Cómo se ve una evidencia

```json
{
  "id_evidencia": 31,
  "tipo_evidencia": "reporte",
  "ruta_evidencia": "/uploads/3f2b8c1e-9a4d-4e7b-b1c2-5d6e7f8a9b0c.jpg",
  "creacion_evidencia": "2026-11-19T18:32:00Z",
  "usuario": { "id_usuario": 5, "nombre_usuario": "Ana López" }
}
```

`ruta_evidencia` es la dirección para mostrar la imagen con `GET /uploads/<archivo>`. `usuario` es quien subió la foto.

#### `POST /reportes/:id/evidencias`

Sube una foto por petición, como `multipart/form-data` con el campo `imagen`. Reglas del archivo:

- Solo JPEG. La app convierte la foto a JPEG antes de subirla, también las del iPhone, que se guardan en HEIC. El servidor revisa el contenido del archivo, no solo la extensión.
- Tamaño máximo: `MAX_UPLOAD_MB` del `.env` (5 MB en el ejemplo).
- El nombre lo genera el servidor; el nombre original se descarta.

Límites, para que nadie llene el disco del servidor:

| Límite | Cuánto | Si se pasa |
|---|---|---|
| Fotos por reporte | 5 de cada tipo: 5 del usuario y 5 de la atención, cada tipo aparte. Es el mismo máximo que tiene el formulario de la app | `422 LIMITE_FOTOS` |
| Subidas por usuario | `MAX_SUBIDAS_HORA` del `.env` (30 en el ejemplo) por hora. Cuentan todos los intentos, también los que fallan. La hora empieza con la primera subida | `429 DEMASIADAS_SUBIDAS`, con `Retry-After` en segundos. Se revisa antes de recibir la foto |
| Espacio libre en el disco | Al guardar la foto debe quedar al menos `MIN_DISCO_LIBRE_MB` libre (1024 en el ejemplo) | `507 SIN_ESPACIO`. Es un problema del servidor, no de la app: el detalle queda en los logs |

Quién puede subir y de qué tipo queda la foto (la app no manda el tipo):

| Quién | Cuándo | Tipo |
|---|---|---|
| Creador del reporte | Mientras está en Reportado | `reporte` |
| Operador asignado | Mientras está en En análisis o En atención | `atencion` |

Respuesta `201`: `{ "evidencia": { ... } }` con la forma de arriba.

Errores: `400 VALIDACION` (no viene el campo `imagen`, viene en otro campo, vienen dos fotos o el id no es válido), `403 SIN_PERMISO` (es un operador que no tiene asignado el reporte), `404 NO_ENCONTRADO` (el reporte no existe o, para un usuario, es de otra persona; igual que en el detalle, para no revelar que existe), `413 ARCHIVO_DEMASIADO_GRANDE`, `415 TIPO_ARCHIVO_INVALIDO`, `422 REPORTE_NO_EDITABLE` (el reporte ya no admite fotos de ese tipo), `422 LIMITE_FOTOS`, `429 DEMASIADAS_SUBIDAS` y `507 SIN_ESPACIO` (ver los límites de arriba).

#### `GET /reportes/:id/evidencias`

Sin cuerpo. Respuesta `200`, con las fotos de los dos tipos de la más antigua a la más reciente:

```json
{
  "evidencias": [
    { "id_evidencia": 31, "tipo_evidencia": "reporte" },
    { "id_evidencia": 40, "tipo_evidencia": "atencion" }
  ]
}
```

Cada elemento tiene la forma completa de una evidencia; en el ejemplo se recortó.

Errores: `400 VALIDACION` (el id no es válido), `404 NO_ENCONTRADO` (el reporte no existe o es de otro usuario).

#### `GET /uploads/<archivo>`

Devuelve la imagen tal cual (no JSON), con el tipo `image/jpeg` y `X-Content-Type-Options: nosniff`, para que el navegador siempre la trate como imagen.

Es pública: no pide token, para que la app la muestre igual en web, iPhone y escritorio sin mandar el token en cada imagen. Nadie llega a una foto sin su enlace, porque el nombre es un UUID generado al azar que solo aparece en `ruta_evidencia`, y esa ruta solo la reciben quienes pueden ver el reporte.

Se manda con `Cache-Control: public, max-age=2592000, immutable` (30 días): como el nombre nunca se repite, la app puede guardarla y no volver a pedirla.

Errores: `404 NO_ENCONTRADO`.

### Historial

#### `GET /reportes/:id/historial`

Sin cuerpo. Solo el creador o un operador. Respuesta `200`, de lo más antiguo a lo más reciente, como una línea de tiempo:

```json
{
  "historial": [
    {
      "id_historial": 101,
      "tipo_historial": "creacion",
      "estado_anterior": null,
      "estado_nuevo": { "id_estado": 1, "nombre_estado": "Reportado", "orden_estado": 1 },
      "descripcion_historial": null,
      "creacion_historial": "2026-11-19T18:30:00Z",
      "usuario": { "id_usuario": 5, "nombre_usuario": "Ana López" }
    },
    {
      "id_historial": 108,
      "tipo_historial": "cambio_estado",
      "estado_anterior": { "id_estado": 1, "nombre_estado": "Reportado", "orden_estado": 1 },
      "estado_nuevo": { "id_estado": 2, "nombre_estado": "En análisis", "orden_estado": 2 },
      "descripcion_historial": "Se revisó en sitio",
      "creacion_historial": "2026-11-20T09:15:00Z",
      "usuario": { "id_usuario": 12, "nombre_usuario": "Operador de prueba" }
    }
  ]
}
```

`usuario` es quien hizo el movimiento. Qué trae cada tipo:

| `tipo_historial` | `estado_anterior` y `estado_nuevo` | `descripcion_historial` |
|---|---|---|
| `creacion` | Solo `estado_nuevo` (Reportado) | `null` |
| `edicion` | `null` | `null` |
| `asignacion` | `null` | `null` |
| `cambio_estado` | Los dos | El comentario del operador, si lo mandó |
| `accion_correctiva` | `null` | La acción que se hizo |
| `cancelacion` | `null` | `null` |

El historial no se modifica ni se borra. La app puede filtrarlo por tipo si solo quiere mostrar, por ejemplo, los cambios de estado.

Errores: `400 VALIDACION` (el id no es válido), `404 NO_ENCONTRADO` (el reporte no existe o es de otro usuario).

### Administración

Las tres rutas son solo para el rol `operador`. Un `usuario` recibe `403 SIN_PERMISO`.

#### `PATCH /reportes/:id/asignar`

Sin cuerpo. El operador de la sesión toma el reporte. Respuesta `200`: `{ "reporte": { ... } }` con `operador` lleno. Se escribe el historial de tipo `asignacion`.

Si el reporte ya era de ese mismo operador, responde `200` sin cambios, salvo que se haya cancelado o ya esté Resuelto.

Errores: `400 VALIDACION` (el id no es un número válido), `403 SIN_PERMISO`, `404 NO_ENCONTRADO`, `409 REPORTE_YA_ASIGNADO` (otro operador lo tomó primero), `422 REPORTE_NO_EDITABLE` (está cancelado o Resuelto).

#### `PATCH /reportes/:id/estado`

Solo el operador asignado al reporte. La app manda el estado al que quiere pasar y, si quiere, un comentario:

```json
{
  "id_estado": 2,
  "descripcion_historial": "Se revisó en sitio"
}
```

| Campo | Regla |
|---|---|
| `id_estado` | Obligatorio, un estado que exista |
| `descripcion_historial` | Opcional, hasta 2000 caracteres |

La API compara el estado que manda la app con el actual:

| El estado que manda la app es… | Respuesta |
|---|---|
| El siguiente (orden actual + 1) | `200`: cambia el estado y escribe el historial de tipo `cambio_estado` |
| Igual al actual (alguien ya lo movió ahí) | `409 ESTADO_DESACTUALIZADO`: la app vuelve a consultar el reporte |
| Se salta un paso, retrocede, o el reporte ya está Resuelto | `422 TRANSICION_INVALIDA` |
| Resuelto, sin ninguna foto de tipo `atencion` | `422 FALTA_EVIDENCIA_ATENCION` |
| Un estado que no existe | `400 VALIDACION` con `campos: { "id_estado": "No existe" }` |

Si el reporte está cancelado, responde `422 REPORTE_NO_EDITABLE` sin importar el estado que se pida.

La app manda el estado de destino, en lugar de pedir "el siguiente", para que una pantalla desactualizada o un doble clic no avancen el reporte dos veces.

Respuesta `200`: `{ "reporte": { ... } }` con el estado nuevo.

Errores: `400 VALIDACION`, `403 SIN_PERMISO` (no es el operador asignado), `404 NO_ENCONTRADO`, `409 ESTADO_DESACTUALIZADO`, `422 REPORTE_NO_EDITABLE` (está cancelado), `422 TRANSICION_INVALIDA`, `422 FALTA_EVIDENCIA_ATENCION`.

#### `POST /reportes/:id/acciones`

Solo el operador asignado, mientras el reporte está en En análisis o En atención. Petición:

```json
{
  "descripcion_historial": "Se colocó una rampa temporal mientras llega la reparación."
}
```

`descripcion_historial` es obligatoria, de 1 a 2000 caracteres.

Respuesta `201`: `{ "historial": { ... } }` con el renglón creado, de tipo `accion_correctiva`, con la forma de `GET /reportes/:id/historial`. No cambia el estado.

Errores: `400 VALIDACION`, `403 SIN_PERMISO` (no es el operador asignado), `404 NO_ENCONTRADO`, `422 REPORTE_NO_EDITABLE` (está cancelado o no está en En análisis ni en En atención).

## Concurrencia

Si dos operadores intentan tomar el mismo reporte al mismo tiempo, no se usa un bloqueo. La actualización lleva la condición en el `WHERE` y la BD la ejecuta de forma atómica:

```sql
UPDATE reportes SET id_operador = 12 WHERE id_reporte = 7 AND id_operador IS NULL;
```

Si afecta 0 filas, otro operador llegó primero y la API responde `409 REPORTE_YA_ASIGNADO`. El cambio de estado funciona igual: `... WHERE id_reporte = 7 AND id_estado = <id del estado actual>`. Si el estado ya cambió, la API responde `409 ESTADO_DESACTUALIZADO` en lugar de pisar el cambio.

## Preguntas abiertas

**Para Julián (BD):**
1. Para `GET /reportes` con un solo endpoint, ¿tu función de listar puede recibir el id del usuario como filtro opcional?
2. Para la concurrencia, ¿tus funciones de asignar y de cambiar estado pueden devolver cuántas filas se actualizaron?
3. Para `PUT /auth/usuario`: ¿puedes agregar a `docs/db-functions.md` una función para actualizar nombre y hash de contraseña?