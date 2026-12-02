// ==========================================  CONTROLADOR REPORTES ==========================================

//----------- IMPORTACIONES -----------
import type { Request, Response } from "express";
import { listarEstados } from "../db/categorias";
import { contarEvidenciasPorTipo } from "../db/evidencias";
import { consultarHistorial, type FilaHistorial } from "../db/historial";
import { enviarError } from "../errores";
import {
  asignarReporte,
  cambiarEstadoReporte,
  cancelarReporte,
  contarReportesPorEstado,
  crearReporte,
  editarReporte,
  listarReportes,
  obtenerReporte,
  ORDEN_ESTADO_FINAL,
  registrarAccionCorrectiva,
  type OrdenReportes,
  type Reporte,
} from "../db/reportes";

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

// Renglón del historial con la forma de GET /reportes/:id/historial
export function historialRespuesta(fila: FilaHistorial) {
  const estado = (e: FilaHistorial["estadoNuevo"]) =>
    e ? { id_estado: e.idEstado, nombre_estado: e.nombreEstado, orden_estado: e.ordenEstado } : null;
  return {
    id_historial: fila.idHistorial,
    tipo_historial: fila.tipoHistorial,
    estado_anterior: estado(fila.estadoAnterior),
    estado_nuevo: estado(fila.estadoNuevo),
    descripcion_historial: fila.descripcionHistorial,
    creacion_historial: fila.creacionHistorial.toISOString(),
    usuario: { id_usuario: fila.usuario.idUsuario, nombre_usuario: fila.usuario.nombreUsuario },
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

// GET /reportes. El usuario solo recibe sus reportes y el operador todos.
export async function listar(req: Request, res: Response) {
  const query = req.validado!.query;
  const esUsuario = req.usuario!.rol.nombreRol === "usuario";

  const reportes = await listarReportes(
    {
      idUsuario: esUsuario ? req.usuario!.idUsuario : undefined,
      idEstado: query.id_estado as number | undefined,
      idCategoria: query.id_categoria as number | undefined,
      texto: query.q as string | undefined,
      cancelados: query.cancelados as boolean | undefined,
    },
    {
      limite: query.limite as number | undefined,
      desde: query.desde as number | undefined,
      orden: query.orden as OrdenReportes | undefined,
    },
  );
  res.json({ reportes: reportes.map(reporteRespuesta) });
}

// GET /reportes/resumen. Arreglo suelto con los 4 estados
export async function resumen(req: Request, res: Response) {
  const query = req.validado!.query;
  const esUsuario = req.usuario!.rol.nombreRol === "usuario";

  const conteos = await contarReportesPorEstado({
    idUsuario: esUsuario ? req.usuario!.idUsuario : undefined,
    idCategoria: query.id_categoria as number | undefined,
    texto: query.q as string | undefined,
  });
  res.json(conteos.map((c) => ({ id_estado: c.idEstado, total: c.total })));
}

// GET /reportes/:id. Al usuario, el reporte de otro le responde 404 igual que uno que no existe
export async function detalle(req: Request, res: Response) {
  const esUsuario = req.usuario!.rol.nombreRol === "usuario";

  const reporte = await obtenerReporte(req.validado!.params.id as number, {
    idUsuario: esUsuario ? req.usuario!.idUsuario : undefined,
  });
  if (!reporte) return enviarError(res, 404, "NO_ENCONTRADO", "El reporte no existe");
  res.json({ reporte: reporteRespuesta(reporte) });
}

// GET /reportes/:id/historial. Sirve para mostrar el historial del reporte por orden del mas viejo al mas nuevo
export async function historial(req: Request, res: Response) {
  const esUsuario = req.usuario!.rol.nombreRol === "usuario";

  const filas = await consultarHistorial(req.validado!.params.id as number, {
    idUsuario: esUsuario ? req.usuario!.idUsuario : undefined,
  });
  if (!filas) return enviarError(res, 404, "NO_ENCONTRADO", "El reporte no existe");
  res.json({ historial: filas.map(historialRespuesta) });
}

// PUT /reportes/:id. Solo lo puede editar el dueño y solo en Reportado
export async function editar(req: Request, res: Response) {
  const cuerpo = req.body as Record<string, unknown>;

  let resultado: Awaited<ReturnType<typeof editarReporte>>;
  try {
    resultado = await editarReporte({
      idReporte: req.validado!.params.id as number,
      idUsuario: req.usuario!.idUsuario,
      titulo: cuerpo.titulo_reporte as string,
      descripcion: cuerpo.descripcion_reporte as string,
      idCategoria: cuerpo.id_categoria as number,
      ubicacion: cuerpo.ubicacion_reporte as string,
      latitud: cuerpo.latitud_reporte as number | null,
      longitud: cuerpo.longitud_reporte as number | null,
    });
  } catch (error) {
    // ERROR P2003: La categoría no existe, igual que al crear
    if ((error as { code?: unknown }).code === "P2003") {
      return res.status(400).json({
        error: { codigo: "VALIDACION", mensaje: "Hay campos inválidos", campos: { id_categoria: "No existe" } },
      });
    }
    throw error;
  }

  if (resultado.resultado === "no_encontrado") return enviarError(res, 404, "NO_ENCONTRADO", "El reporte no existe");
  if (resultado.resultado === "no_editable") {
    return enviarError(res, 422, "REPORTE_NO_EDITABLE", "El reporte ya no se puede editar: solo se edita mientras está en Reportado");
  }
  res.json({ reporte: reporteRespuesta(resultado.reporte) });
}

// PATCH /reportes/:id/cancelar. No se borra: Queda marcado como cancelado
export async function cancelar(req: Request, res: Response) {
  const resultado = await cancelarReporte({
    idReporte: req.validado!.params.id as number,
    idUsuario: req.usuario!.idUsuario,
    razon: req.body.razon_cancelacion_reporte as string | null,
  });

  if (resultado.resultado === "no_encontrado") return enviarError(res, 404, "NO_ENCONTRADO", "El reporte no existe");
  if (resultado.resultado === "no_editable") {
    return enviarError(res, 422, "REPORTE_NO_EDITABLE", "El reporte ya no se puede cancelar: solo se cancela mientras está en Reportado");
  }
  res.json({ reporte: reporteRespuesta(resultado.reporte) });
}

// PATCH /reportes/:id/asignar. El operador toma el reporte si no esta asignado.
export async function asignar(req: Request, res: Response) {
  const idReporte = req.validado!.params.id as number;
  const idOperador = req.usuario!.idUsuario;

  const { actualizadas, reporte } = await asignarReporte({ idReporte, idOperador });
  if (actualizadas === 1) return res.json({ reporte: reporteRespuesta(reporte!) });

  const actual = await obtenerReporte(idReporte);
  if (!actual) return enviarError(res, 404, "NO_ENCONTRADO", "El reporte no existe");
  // El creador puede cancelarlo aunque ya lo haya tomado un operador
  if (actual.canceladoReporte || actual.estado.ordenEstado === ORDEN_ESTADO_FINAL) {
    return enviarError(res, 422, "REPORTE_NO_EDITABLE", "El reporte ya no se puede tomar: está cancelado o Resuelto");
  }
  if (actual.operador?.idUsuario === idOperador) return res.json({ reporte: reporteRespuesta(actual) });
  return enviarError(res, 409, "REPORTE_YA_ASIGNADO", "Otro operador ya tomó este reporte");
}

// PATCH /reportes/:id/estado. Sirve para que solo el operador asignado pueda pasar al estado siguiente
export async function cambiarEstado(req: Request, res: Response) {
  const idReporte = req.validado!.params.id as number;
  const idOperador = req.usuario!.idUsuario;
  const cuerpo = req.body as Record<string, unknown>;

  const reporte = await obtenerReporte(idReporte);
  if (!reporte) return enviarError(res, 404, "NO_ENCONTRADO", "El reporte no existe");
  if (reporte.operador?.idUsuario !== idOperador) {
    return enviarError(res, 403, "SIN_PERMISO", "Solo el operador asignado puede cambiar el estado");
  }
  if (reporte.canceladoReporte) {
    return enviarError(res, 422, "REPORTE_NO_EDITABLE", "El reporte está cancelado");
  }

  const nuevo = (await listarEstados()).find((e) => e.idEstado === cuerpo.id_estado);
  if (!nuevo) {
    return res.status(400).json({
      error: { codigo: "VALIDACION", mensaje: "Hay campos inválidos", campos: { id_estado: "No existe" } },
    });
  }
  // Validacion para el reporte igual al actual, lo que quiere decir que alguien ya lo movio ahi o fue un doble clic
  if (nuevo.ordenEstado === reporte.estado.ordenEstado) {
    return enviarError(res, 409, "ESTADO_DESACTUALIZADO", "El reporte ya está en ese estado. Vuelve a consultarlo");
  }
  if (nuevo.ordenEstado !== reporte.estado.ordenEstado + 1) {
    return enviarError(res, 422, "TRANSICION_INVALIDA", "Solo se puede pasar al estado siguiente");
  }
  // Para marcarlo como Resuelto tiene que haber al menos una foto de atención
  if (nuevo.ordenEstado === ORDEN_ESTADO_FINAL && (await contarEvidenciasPorTipo(idReporte)).atencion === 0) {
    return enviarError(res, 422, "FALTA_EVIDENCIA_ATENCION", "Sube una foto de la atención antes de marcarlo como Resuelto");
  }

  const { actualizadas, reporte: cambiado } = await cambiarEstadoReporte({
    idReporte,
    idUsuario: idOperador,
    idEstadoActual: reporte.estado.idEstado,
    idEstadoNuevo: nuevo.idEstado,
    descripcion: cuerpo.descripcion_historial as string | null,
  });
  if (actualizadas === 0) {
    return enviarError(res, 409, "ESTADO_DESACTUALIZADO", "El estado del reporte cambió. Vuelve a consultarlo");
  }
  res.json({ reporte: reporteRespuesta(cambiado!) });
}

// POST /reportes/:id/acciones. Solo el operador asignado puede registrar la accion
export async function registrarAccion(req: Request, res: Response) {
  const resultado = await registrarAccionCorrectiva({
    idReporte: req.validado!.params.id as number,
    idOperador: req.usuario!.idUsuario,
    descripcion: req.body.descripcion_historial as string,
  });

  if (resultado.resultado === "no_encontrado") return enviarError(res, 404, "NO_ENCONTRADO", "El reporte no existe");
  if (resultado.resultado === "sin_permiso") {
    return enviarError(res, 403, "SIN_PERMISO", "Solo el operador asignado puede registrar acciones");
  }
  if (resultado.resultado === "no_editable") {
    return enviarError(res, 422, "REPORTE_NO_EDITABLE", "Solo se registran acciones en En análisis o En atención");
  }
  res.status(201).json({ historial: historialRespuesta(resultado.historial) });
}
