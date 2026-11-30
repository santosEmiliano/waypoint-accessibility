// --------------   RUTAS REPORTES  ----------------------
import { Router } from "express";
import { autenticar, requerirRol } from "../auth/middleware";
import { crear } from "../controllers/reportes";
import { esquemas } from "../middlewares/esquemas";
import { validar } from "../middlewares/validacion";

export const rutasReportes = Router();

// Ruta para crear un reporte.
rutasReportes.post("/", autenticar, requerirRol("usuario"), validar(esquemas.crearReporte), crear);
