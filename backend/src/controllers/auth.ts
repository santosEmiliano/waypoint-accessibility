// --------------  CONTROLADOR AUTH --------------

//Importaciones 
import type { Request, Response } from "express";
import { hashearContrasena } from "../auth/contrasenas";
import { crearAlmacenRedis } from "../auth/sesiones";
import { emitirToken } from "../auth/token";
import { CorreoDuplicadoError, crearUsuario, type UsuarioPublico } from "../db/usuarios";
import { enviarError } from "../errores";
import { obtenerRedis } from "../redis";

// Convertimos el usuario a como lo pide el contrato de la api. Campo por campo, para que el hash nunca se filtre por error.
export function usuarioRespuesta(usuario: UsuarioPublico) {
  return {
    id_usuario: usuario.idUsuario,
    nombre_usuario: usuario.nombreUsuario,
    correo_usuario: usuario.correoUsuario,
    nombre_rol: usuario.rol.nombreRol,
    creacion_usuario: usuario.creacionUsuario.toISOString(),
  };
}

const almacenSesiones = async () => crearAlmacenRedis(await obtenerRedis());

// POST /auth/registro. El cuerpo ya viene validado (esquemas.registro)
export async function registrar(req: Request, res: Response) {
  const { nombre_usuario, correo_usuario, contrasena_usuario } = req.body as Record<string, string>;

  let usuario: UsuarioPublico;
  try {
    usuario = await crearUsuario({
      nombre: nombre_usuario,
      correo: correo_usuario,
      contrasenaHash: await hashearContrasena(contrasena_usuario),
    });
  } catch (error) {
    if (error instanceof CorreoDuplicadoError) {
      return enviarError(res, 409, "CORREO_REGISTRADO", error.message);
    }
    throw error;
  }

  // Entra directo, sin pedir el login otra vez
  const token = await emitirToken(await almacenSesiones(), usuario.idUsuario);
  res.status(201).json({ token, usuario: usuarioRespuesta(usuario) });
}
