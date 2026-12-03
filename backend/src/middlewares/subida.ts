// Recibe la foto de POST /reportes/:id/evidencias en memoria. El controlador revisa que sea JPEG.
import path from "node:path";
import type { NextFunction, Request, Response } from "express";
import multer from "multer";

// Carpeta donde se guardan las fotos.
export const CARPETA_UPLOADS = path.resolve(process.env.UPLOADS_DIR || "uploads");

export const MAX_UPLOAD_MB = Number(process.env.MAX_UPLOAD_MB) || 5;

// Espacio que siempre se deja libre en el disco, para que MySQL y Redis no se queden sin donde escribir
export const MIN_DISCO_LIBRE_MB = Number(process.env.MIN_DISCO_LIBRE_MB) || 1024;

// Una sola foto por peticion y casi nada de texto.
const subida = multer({
  storage: multer.memoryStorage(),
  limits: { fileSize: MAX_UPLOAD_MB * 1024 * 1024, files: 1, fields: 5 },
}).single("imagen");

export function recibirImagen(req: Request, res: Response, next: NextFunction) {
  subida(req, res, (error: unknown) => {
    if (!error) return next();
    if (error instanceof multer.MulterError && error.code === "LIMIT_FILE_SIZE") {
      return res.status(413).json({
        error: { codigo: "ARCHIVO_DEMASIADO_GRANDE", mensaje: `La imagen pasa de ${MAX_UPLOAD_MB} MB` },
      });
    }
    // Otro campo, mas de un archivo o un multipart mal armado: Es error del cliente
    res.status(400).json({
      error: { codigo: "VALIDACION", mensaje: "No se pudo leer la imagen", campos: { imagen: "Manda una sola foto en el campo imagen" } },
    });
  });
}
