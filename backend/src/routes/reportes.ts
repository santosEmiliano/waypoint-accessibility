// --------------   RUTAS REPORTES  ----------------------
import { Router } from "express";
import { autenticar, requerirRol, soloOperador } from "../auth/middleware";
import { asignar, cambiarEstado, cancelar, crear, detalle, editar, historial, listar, registrarAccion, resumen } from "../controllers/reportes";
import { esquemas } from "../middlewares/esquemas";
import { validar } from "../middlewares/validacion";

export const rutasReportes = Router();

// Ruta para crear un reporte.
rutasReportes.post("/", autenticar, requerirRol("usuario"), validar(esquemas.crearReporte), crear);

// Ruta para listar los reportes, con filtros y por paginas.
rutasReportes.get("/", autenticar, validar(esquemas.listarReportes), listar);

// Ruta para el conteo por estado de la pantalla principal
// Va antes de /:id para que "resumen" no se tome como id
rutasReportes.get("/resumen", autenticar, validar(esquemas.resumenReportes), resumen);

// Ruta para el detalle de un reporte.
rutasReportes.get("/:id", autenticar, validar(esquemas.idReporte), detalle);

// Ruta para el historial de un reporte. El creador o un operador.
rutasReportes.get("/:id/historial", autenticar, validar(esquemas.idReporte), historial);

// Ruta para editar un reporte. Mientras esta en estado de "Reportado".
rutasReportes.put("/:id", autenticar, requerirRol("usuario"), validar(esquemas.editarReporte), editar);

// Ruta para cancelar un reporte. Mientras esta en reportado
rutasReportes.patch("/:id/cancelar", autenticar, requerirRol("usuario"), validar(esquemas.cancelarReporte), cancelar);

// Ruta para que el operador tome un reporte.
rutasReportes.patch("/:id/asignar", autenticar, soloOperador, validar(esquemas.idReporte), asignar);

// Ruta para pasar un reporte al estado siguiente.
rutasReportes.patch("/:id/estado", autenticar, soloOperador, validar(esquemas.cambiarEstado), cambiarEstado);

// Ruta para registrar una accion correctiva en el historial.
rutasReportes.post("/:id/acciones", autenticar, soloOperador, validar(esquemas.accionCorrectiva), registrarAccion);
