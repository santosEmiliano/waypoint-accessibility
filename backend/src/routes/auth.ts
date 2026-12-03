// --------------   RUTAS AUTH  ----------------------
import { Router } from "express";
import { autenticar } from "../auth/middleware";
import {
  actualizarPerfil,
  cerrarSesionActual,
  iniciarSesion,
  obtenerUsuario,
  reenviarCodigo,
  registrar,
  verificarCorreo,
} from "../controllers/auth";
import { esquemas } from "../middlewares/esquemas";
import { validar } from "../middlewares/validacion";

export const rutasAuth = Router();

// Ruta para el registro. 
rutasAuth.post("/registro", validar(esquemas.registro), registrar);

// Ruta para crear la cuenta con el codigo que llego al correo.
rutasAuth.post("/verificar", validar(esquemas.verificarCorreo), verificarCorreo);

// Ruta para pedir otro codigo.
rutasAuth.post("/reenviar-codigo", validar(esquemas.reenviarCodigo), reenviarCodigo);

// Ruta para el inicio de sesion.
rutasAuth.post("/login", validar(esquemas.login), iniciarSesion);

// Ruta para consultar el usuario de la sesion.
rutasAuth.get("/usuario", autenticar, obtenerUsuario);

// Ruta para editar el nombre o la contraseña del usuario de la sesion.
rutasAuth.put("/usuario", autenticar, validar(esquemas.actualizarUsuario), actualizarPerfil);

// Ruta para cerrar sesion.
rutasAuth.post("/logout", cerrarSesionActual);