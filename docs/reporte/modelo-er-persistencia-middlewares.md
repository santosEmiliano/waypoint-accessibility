# Reporte técnico: modelo entidad-relación, persistencia y middlewares

Secciones de Julián para el reporte técnico (issue #68). Santos las une con las demás en el documento final. Explican qué se decidió y por qué; el detalle de cada función y cada restricción está en los documentos que se citan al final de cada parte.

## 1. Modelo entidad-relación

### 1.1 Diagrama

![Diagrama entidad-relación](../../database/modelo_er.png)

El modelo se hizo en MySQL Workbench (`database/waypoint.mwb`). Tiene 7 tablas y 11 llaves foráneas. Las cinco entidades que pide el proyecto son usuarios, reportes, categorías, estados y evidencias; `roles` e `historial` completan las reglas del sistema.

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

**Las evidencias guardan solo la ruta del archivo.** La imagen va en la carpeta `uploads/` del servidor y la BD guarda el nombre (`ruta_evidencia`, único). Meter las imágenes en la BD la haría crecer y volvería lenta cada consulta y cada respaldo. El nombre lo genera el servidor (un UUID), nunca el que manda la app, para evitar que alguien escriba fuera de la carpeta con un nombre como `../../archivo`. `tipo_evidencia` distingue la foto del reporte (`reporte`) de la foto de la atención (`atencion`), que es la que exige la regla para pasar a Resuelto.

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
- **Valores únicos:** el correo (sin distinguir mayúsculas: `ANA@x.com` y `ana@x.com` son el mismo), la ruta de cada evidencia, los nombres de los catálogos y la posición de cada estado.
- **13 restricciones `CHECK`:** coordenadas dentro de rango y siempre las dos juntas, textos que no queden vacíos o con solo espacios, razón de cancelación solo si el reporte está cancelado, los estados correctos en cada tipo de movimiento del historial (una creación lleva solo el estado nuevo; un cambio de estado lleva los dos y distintos) y acciones correctivas siempre con descripción.

Un `CHECK` solo ve la fila que se guarda: no puede consultar otra tabla. Las reglas que cruzan tablas quedan en el código, en un lugar fijo:

| Regla | Dónde se revisa |
|---|---|
| El estado avanza un paso a la vez | La API, antes de llamar a `cambiarEstadoReporte` |
| No se pasa a Resuelto sin una foto de `atencion` | La API, con `contarEvidenciasPorTipo` |
| Solo el dueño cancela, y solo mientras está en Reportado | `cancelarReporte`, con las condiciones dentro del `UPDATE` |
| Un reporte cancelado no se asigna ni cambia de estado | `asignarReporte` y `cambiarEstadoReporte` |

Se descartaron los triggers para estas reglas: complican las migraciones (MySQL pide permisos extra al usuario que migra cuando el binlog está activo) y esconden la lógica en un lugar que el equipo no revisa.

Detalle: `database/README.md` y `docs/restricciones-bd.md`.
