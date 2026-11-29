// --------------   RUTAS AUTH  ----------------------
import { Router } from "express";
import { iniciarSesion, registrar } from "../controllers/auth";
import { esquemas } from "../middlewares/esquemas";
import { validar } from "../middlewares/validacion";

export const rutasAuth = Router();

// Ruta para el registro. 
rutasAuth.post("/registro", validar(esquemas.registro), registrar);

// Ruta para el inicio de sesión.
rutasAuth.post("/login", validar(esquemas.login), iniciarSesion);