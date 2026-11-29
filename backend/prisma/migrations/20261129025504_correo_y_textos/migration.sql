-- Dos huecos que encontró la revisión final de la BD (detalle en docs/restricciones-bd.md).
-- Prisma no sabe declarar ni la collation de una columna ni los CHECK, así que van a mano.

-- 1. El correo distinguía mayúsculas (bien) pero tampoco acentos ni la ß (mal): con
--    utf8mb4_unicode_ci, "josé@x.com" y "jose@x.com" eran el mismo correo, así que el login con uno
--    encontraba la cuenta del otro y el segundo no se podía registrar. utf8mb4_0900_as_ci sigue sin
--    distinguir mayúsculas, pero sí acentos y la ß. Se reconstruye el índice único del correo.
ALTER TABLE `usuarios` MODIFY `correo_usuario` VARCHAR(200) NOT NULL COLLATE utf8mb4_0900_as_ci;

-- 2. Los CHECK de textos obligatorios usaban CHAR_LENGTH(TRIM(...)) > 0, pero TRIM de MySQL solo quita
--    espacios: un texto de puros tabuladores, saltos de línea o espacios de no separación pasaba.
--    Ahora se pide al menos un carácter que no sea espacio en blanco de ningún tipo.
ALTER TABLE `reportes` DROP CHECK `chk_reportes_titulo`;
ALTER TABLE `reportes` ADD CONSTRAINT `chk_reportes_titulo` CHECK (REGEXP_LIKE(`titulo_reporte`, '[^[:space:]]'));

ALTER TABLE `reportes` DROP CHECK `chk_reportes_descripcion`;
ALTER TABLE `reportes` ADD CONSTRAINT `chk_reportes_descripcion` CHECK (REGEXP_LIKE(`descripcion_reporte`, '[^[:space:]]'));

ALTER TABLE `reportes` DROP CHECK `chk_reportes_ubicacion`;
ALTER TABLE `reportes` ADD CONSTRAINT `chk_reportes_ubicacion` CHECK (REGEXP_LIKE(`ubicacion_reporte`, '[^[:space:]]'));

ALTER TABLE `usuarios` DROP CHECK `chk_usuarios_nombre`;
ALTER TABLE `usuarios` ADD CONSTRAINT `chk_usuarios_nombre` CHECK (REGEXP_LIKE(`nombre_usuario`, '[^[:space:]]'));

ALTER TABLE `evidencias` DROP CHECK `chk_evidencias_ruta`;
ALTER TABLE `evidencias` ADD CONSTRAINT `chk_evidencias_ruta` CHECK (REGEXP_LIKE(`ruta_evidencia`, '[^[:space:]]'));

ALTER TABLE `historial` DROP CHECK `chk_historial_accion_descripcion`;
ALTER TABLE `historial` ADD CONSTRAINT `chk_historial_accion_descripcion` CHECK (
  `tipo_historial` <> 'accion_correctiva'
  OR (`descripcion_historial` IS NOT NULL AND REGEXP_LIKE(`descripcion_historial`, '[^[:space:]]'))
);
