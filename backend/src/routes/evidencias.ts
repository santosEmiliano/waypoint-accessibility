// --------------   RUTAS EVIDENCIAS  ----------------------
import { Router } from "express";
import { autenticar } from "../auth/middleware";
import { subir } from "../controllers/evidencias";
import { esquemas } from "../middlewares/esquemas";
import { recibirImagen } from "../middlewares/subida";
import { validar } from "../middlewares/validacion";

export const rutasEvidencias = Router();

// Ruta para subir una foto de un reporte. El creador o el operador asignado.
rutasEvidencias.post("/:id/evidencias", autenticar, validar(esquemas.idReporte), recibirImagen, subir);
