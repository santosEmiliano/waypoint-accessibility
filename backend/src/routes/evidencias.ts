// --------------   RUTAS EVIDENCIAS  ----------------------
import { Router } from "express";
import { autenticar } from "../auth/middleware";
import { listar, subir } from "../controllers/evidencias";
import { esquemas } from "../middlewares/esquemas";
import { limitarSubidas } from "../middlewares/limite-subidas";
import { recibirImagen } from "../middlewares/subida";
import { validar } from "../middlewares/validacion";

export const rutasEvidencias = Router();

// Ruta para subir una foto de un reporte.
rutasEvidencias.post("/:id/evidencias", autenticar, validar(esquemas.idReporte), limitarSubidas, recibirImagen, subir);

// Ruta para ver las fotos de un reporte.
rutasEvidencias.get("/:id/evidencias", autenticar, validar(esquemas.idReporte), listar);
