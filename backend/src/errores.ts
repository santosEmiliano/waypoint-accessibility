// Formato de error de toda la API: { error: { codigo, mensaje } } (ver docs/api.md, sección de errores)
import type { NextFunction, Request, Response } from "express";

export function enviarError(res: Response, estado: number, codigo: string, mensaje: string) {
  return res.status(estado).json({ error: { codigo, mensaje } });
}

// 404: ninguna ruta respondió
export function rutaNoEncontrada(req: Request, res: Response) {
  enviarError(res, 404, "RUTA_NO_ENCONTRADA", "La ruta no existe");
}

// `status` 4xx + `expose`: error del cliente. `type` lo pone body-parser y `code` zlib
type ErrorDeExpress = Error & { type?: string; status?: number; expose?: boolean; code?: string };

// Errores del cliente que ya conocemos, por `type` o `code`
const MENSAJES_PETICION: Record<string, string> = {
  "entity.parse.failed": "El cuerpo no es un JSON válido",
  "entity.too.large": "El cuerpo de la petición es demasiado grande",
  "charset.unsupported": "El cuerpo debe estar en UTF-8",
  "encoding.unsupported": "La compresión del cuerpo no es compatible",
  Z_DATA_ERROR: "El cuerpo comprimido está dañado",
};

// Manejador de errores (Express lo reconoce por sus 4 parámetros).
export function manejarErrores(error: ErrorDeExpress, req: Request, res: Response, next: NextFunction) {
  // Ya se empezó a responder: que Express cierre la conexión
  if (res.headersSent) {
    return next(error);
  }

  // URL mal escrita como /reportes/%
  if (error instanceof URIError) {
    return res.status(400).json({ error: { codigo: "VALIDACION", mensaje: "La URL no es válida", campos: {} } });
  }

  // Error del cliente: 400, no 500. Lleva `campos` vacío como todo VALIDACION del contrato
  if (error.expose && error.status && error.status >= 400 && error.status < 500) {
    const conocido = MENSAJES_PETICION[error.type ?? error.code ?? ""];
    if (conocido) {
      return res.status(400).json({ error: { codigo: "VALIDACION", mensaje: conocido, campos: {} } });
    }
    // No contemplado: una línea en el log, sin traza
    console.warn(`Petición rechazada (${error.status}): ${error.type ?? error.code ?? "sin tipo"} - ${error.message}`);
    return res.status(400).json({ error: { codigo: "VALIDACION", mensaje: "No se pudo leer la petición", campos: {} } });
  }

  console.error(error);
  return enviarError(res, 500, "ERROR_INTERNO", "Ocurrió un error en el servidor");
}
