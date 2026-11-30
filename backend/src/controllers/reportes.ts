// ==========================================  CONTROLADOR REPORTES ==========================================

//----------- IMPORTACIONES -----------
import type { Request, Response } from "express";
import { crearReporte, type Reporte } from "../db/reportes";

// ----------- FUNCIONES -----------

// Convertimos el reporte a como lo pide el contrato de la API. Las coordenadas llegan como Decimal de Prisma
export function reporteRespuesta(reporte: Reporte) {
  return {
    id_reporte: reporte.idReporte,
    titulo_reporte: reporte.tituloReporte,
    descripcion_reporte: reporte.descripcionReporte,
    ubicacion_reporte: reporte.ubicacionReporte,
    latitud_reporte: reporte.latitudReporte === null ? null : Number(reporte.latitudReporte),
    longitud_reporte: reporte.longitudReporte === null ? null : Number(reporte.longitudReporte),
    cancelado_reporte: reporte.canceladoReporte,
    razon_cancelacion_reporte: reporte.razonCancelacionReporte,
    creacion_reporte: reporte.creacionReporte.toISOString(),
    actualizacion_reporte: reporte.actualizacionReporte.toISOString(),
    categoria: { id_categoria: reporte.categoria.idCategoria, nombre_categoria: reporte.categoria.nombreCategoria },
    estado: {
      id_estado: reporte.estado.idEstado,
      nombre_estado: reporte.estado.nombreEstado,
      orden_estado: reporte.estado.ordenEstado,
    },
    usuario: { id_usuario: reporte.usuario.idUsuario, nombre_usuario: reporte.usuario.nombreUsuario },
    operador: reporte.operador
      ? { id_usuario: reporte.operador.idUsuario, nombre_usuario: reporte.operador.nombreUsuario }
      : null,
  };
}

// POST /reportes. El cuerpo ya viene validado por esquemas.crearReporte
export async function crear(req: Request, res: Response) {
  const cuerpo = req.body as Record<string, unknown>;

  let reporte: Reporte;
  try {
    reporte = await crearReporte({
      idUsuario: req.usuario!.idUsuario,
      titulo: cuerpo.titulo_reporte as string,
      descripcion: cuerpo.descripcion_reporte as string,
      idCategoria: cuerpo.id_categoria as number,
      ubicacion: cuerpo.ubicacion_reporte as string,
      latitud: cuerpo.latitud_reporte as number | null,
      longitud: cuerpo.longitud_reporte as number | null,
    });
  } catch (error) {
    // ERROR P2003: La categoría no existe (el usuario sale del token, así que sí existe)
    if ((error as { code?: unknown }).code === "P2003") {
      return res.status(400).json({
        error: { codigo: "VALIDACION", mensaje: "Hay campos inválidos", campos: { id_categoria: "No existe" } },
      });
    }
    throw error;
  }

  res.status(201).json({ reporte: reporteRespuesta(reporte) });
}
