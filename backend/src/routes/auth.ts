// --------------   RUTAS AUTH  ----------------------
import { Router } from "express";
import { autenticar } from "../auth/middleware";
import { cerrarSesionActual, iniciarSesion, obtenerUsuario, registrar } from "../controllers/auth";
import { esquemas } from "../middlewares/esquemas";
import { validar } from "../middlewares/validacion";

export const rutasAuth = Router();

// Ruta para el registro. 
rutasAuth.post("/registro", validar(esquemas.registro), registrar);

// Ruta para el inicio de sesión.
rutasAuth.post("/login", validar(esquemas.login), iniciarSesion);

// Ruta para consultar el usuario de la sesión.
rutasAuth.get("/usuario", autenticar, obtenerUsuario);

// Ruta para cerrar sesión.
rutasAuth.post("/logout", cerrarSesionActual);