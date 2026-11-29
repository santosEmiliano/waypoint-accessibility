// --------------   RUTAS AUTH  ----------------------
import { Router } from "express";
import { registrar } from "../controllers/auth";
import { esquemas } from "../middlewares/esquemas";
import { validar } from "../middlewares/validacion";

export const rutasAuth = Router();

// Ruta para el registro. 
rutasAuth.post("/registro", validar(esquemas.registro), registrar);