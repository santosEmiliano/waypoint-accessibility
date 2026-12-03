// ==========================================  CONTROLADOR EVIDENCIAS ==========================================

//----------- IMPORTACIONES -----------
import { randomUUID } from "node:crypto";
import { mkdir, statfs, unlink, writeFile } from "node:fs/promises";
import path from "node:path";
import type { Request, Response } from "express";
import { contarEvidenciasPorTipo, guardarEvidencia, listarEvidencias, type Evidencia, type TipoEvidencia } from "../db/evidencias";
import { obtenerReporte, ORDEN_ESTADO_INICIAL, ORDENES_CON_ACCIONES } from "../db/reportes";
import { enviarError } from "../errores";
import { CARPETA_UPLOADS, MIN_DISCO_LIBRE_MB } from "../middlewares/subida";

// ----------- CONSTANTES -----------

// Limite de fotos por reporte (5 - usuario, 5 - atencion)
export const MAX_FOTOS_POR_TIPO = 5;

// ----------- FUNCIONES -----------

// Evidencia como la pide el contrato de la API
export function evidenciaRespuesta(evidencia: Evidencia) {
  return {
    id_evidencia: evidencia.idEvidencia,
    tipo_evidencia: evidencia.tipoEvidencia,
    ruta_evidencia: evidencia.rutaEvidencia,
    creacion_evidencia: evidencia.creacionEvidencia.toISOString(),
    usuario: { id_usuario: evidencia.usuario.idUsuario, nombre_usuario: evidencia.usuario.nombreUsuario },
  };
}

// Todo JPEG empieza con FF D8 FF, sin importar la extensión que traiga
function esJpeg(bytes: Buffer) {
  return bytes.length > 3 && bytes[0] === 0xff && bytes[1] === 0xd8 && bytes[2] === 0xff;
}

// POST /reportes/:id/evidencias. Sirve para subir la foto del reporte
export async function subir(req: Request, res: Response) {
  const archivo = req.file;
  if (!archivo) {
    return res.status(400).json({
      error: { codigo: "VALIDACION", mensaje: "Hay campos inválidos", campos: { imagen: "Es obligatoria" } },
    });
  }
  if (!esJpeg(archivo.buffer)) return enviarError(res, 415, "TIPO_ARCHIVO_INVALIDO", "La imagen debe ser JPEG");

  const yo = req.usuario!;
  const esUsuario = yo.rol.nombreRol === "usuario";
  const reporte = await obtenerReporte(req.validado!.params.id as number, {
    idUsuario: esUsuario ? yo.idUsuario : undefined,
  });
  if (!reporte) return enviarError(res, 404, "NO_ENCONTRADO", "El reporte no existe");

  let tipo: TipoEvidencia;
  if (esUsuario) {
    if (reporte.canceladoReporte || reporte.estado.ordenEstado !== ORDEN_ESTADO_INICIAL) {
      return enviarError(res, 422, "REPORTE_NO_EDITABLE", "Solo puedes subir fotos mientras el reporte está en Reportado");
    }
    tipo = "reporte";
  } else {
    if (reporte.operador?.idUsuario !== yo.idUsuario) {
      return enviarError(res, 403, "SIN_PERMISO", "Solo el operador asignado puede subir fotos de la atención");
    }
    if (reporte.canceladoReporte || !ORDENES_CON_ACCIONES.includes(reporte.estado.ordenEstado)) {
      return enviarError(res, 422, "REPORTE_NO_EDITABLE", "Solo se suben fotos de la atención en En análisis o En atención");
    }
    tipo = "atencion";
  }

  // Se revisa el tope antes de escribir la foto, cada tipo cuenta aparte.
  if ((await contarEvidenciasPorTipo(reporte.idReporte))[tipo] >= MAX_FOTOS_POR_TIPO) {
    const deQuien = tipo === "reporte" ? "del reporte" : "de la atención";
    return enviarError(res, 422, "LIMITE_FOTOS", `El reporte ya tiene las ${MAX_FOTOS_POR_TIPO} fotos ${deQuien} que se permiten`);
  }

  // El nombre original no se usa, el servidor genera uno al azar
  const nombre = `${randomUUID()}.jpg`;
  const destino = path.join(CARPETA_UPLOADS, nombre);
  await mkdir(CARPETA_UPLOADS, { recursive: true });

  // Freno de disco para que no se llene.
  const disco = await statfs(CARPETA_UPLOADS);
  if (disco.bavail * disco.bsize - archivo.size < MIN_DISCO_LIBRE_MB * 1024 * 1024) {
    console.error(`Subida rechazada: quedan menos de ${MIN_DISCO_LIBRE_MB} MB libres en el disco`);
    return enviarError(res, 507, "SIN_ESPACIO", "El servidor no tiene espacio para más fotos. Intenta más tarde");
  }

  await writeFile(destino, archivo.buffer);

  try {
    const evidencia = await guardarEvidencia({
      idReporte: reporte.idReporte,
      idUsuario: yo.idUsuario,
      tipo,
      ruta: `/uploads/${nombre}`,
    });
    res.status(201).json({ evidencia: evidenciaRespuesta(evidencia) });
  } catch (error) {
    // Si la BD falla, que no quede una foto sin registro
    await unlink(destino).catch(() => {});
    throw error;
  }
}

// GET /reportes/:id/evidencias. Sirve para listar las fotos
export async function listar(req: Request, res: Response) {
  const esUsuario = req.usuario!.rol.nombreRol === "usuario";
  const evidencias = await listarEvidencias(req.validado!.params.id as number, {
    idUsuario: esUsuario ? req.usuario!.idUsuario : undefined,
  });
  if (!evidencias) return enviarError(res, 404, "NO_ENCONTRADO", "El reporte no existe");
  res.json({ evidencias: evidencias.map(evidenciaRespuesta) });
}
