// ==========================================  CONTROLADOR AUTH ==========================================

//----------- IMPORTACIONES -----------
import type { Request, Response } from "express";
import { HASH_FALSO, hashearContrasena, verificarContrasena } from "../auth/contrasenas";
import { extraerToken } from "../auth/middleware";
import { crearAlmacenRedis } from "../auth/sesiones";
import { cerrarSesion, emitirToken } from "../auth/token";
import {
  actualizarUsuario,
  buscarUsuarioPorCorreo,
  CorreoDuplicadoError,
  crearUsuario,
  type UsuarioPublico,
} from "../db/usuarios";
import { enviarError } from "../errores";
import { obtenerRedis } from "../redis";

//----------- CONSTANTES -----------

const MAX_INTENTOS_LOGIN = 5;
const VENTANA_LOGIN_SEGUNDOS = 15 * 60;

const almacenSesiones = async () => crearAlmacenRedis(await obtenerRedis());
const claveIntentos = (correo: string) => `intentos-login:${correo}`;

// ----------- FUNCIONES -----------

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

// RATE LIMIT 
// Se hizo el Rate Limit a 5 intentos y el bloqueo es por medio de correo dura 15 min, se hizo por correo y no por IP ya que en la uni todos salen por la misma IP publica.

//Validacion para contar el intento antes de comparar la contraseña y no saltarse el limite
async function contarIntento(correo: string): Promise<number | null> {
  const redis = await obtenerRedis();
  const clave = claveIntentos(correo);
  // La ventana empieza con el primer intento; los siguientes no la alargan
  await redis.set(clave, "0", { expiration: { type: "EX", value: VENTANA_LOGIN_SEGUNDOS }, condition: "NX" });
  if ((await redis.incr(clave)) <= MAX_INTENTOS_LOGIN) return null;
  return Math.max(1, await redis.ttl(clave));
}

// POST /auth/registro. El cuerpo ya viene validado por esquemas.registro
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

// POST /auth/login. Correo inexistente y contraseña incorrecta responden igual segun el contrato de la API
// Aqui se hace la validacion del Rate Limit
export async function iniciarSesion(req: Request, res: Response) {
  const { correo_usuario, contrasena_usuario } = req.body as Record<string, string>;

  const espera = await contarIntento(correo_usuario);
  // Cuando esta bloqueado responde sin comparar, aunque la contraseña sea la correcta.
  if (espera !== null) {
    res.set("Retry-After", String(espera));
    return enviarError(res, 429, "DEMASIADOS_INTENTOS", "Demasiados intentos fallidos. Espera unos minutos e intenta de nuevo");
  }

  // Trae el usuario con el hash de su contraseña, solo para compararla.
  const usuario = await buscarUsuarioPorCorreo(correo_usuario);
  const correcta = await verificarContrasena(contrasena_usuario, usuario?.contrasenaUsuario ?? HASH_FALSO);
  if (!usuario || !correcta) {
    return enviarError(res, 401, "CREDENCIALES_INVALIDAS", "Correo o contraseña incorrectos");
  }

  await (await obtenerRedis()).del(claveIntentos(correo_usuario));
  const token = await emitirToken(await almacenSesiones(), usuario.idUsuario);
  //Aqui se pasa a snake_case para el frontend
  res.json({ token, usuario: usuarioRespuesta(usuario) });
}

// GET /auth/usuario. La función`autenticar` ya dejó en req.usuario el usuario
export function obtenerUsuario(req: Request, res: Response) {
  res.json({ usuario: usuarioRespuesta(req.usuario!) });
}

// POST /auth/logout. Va sin la función `autenticar` ya que responde un 204 token falte o ya no sirva
export async function cerrarSesionActual(req: Request, res: Response) {
  const token = extraerToken(req);
  if (token) await cerrarSesion(await almacenSesiones(), token);
  res.status(204).end();
}

// PUT /auth/usuario. esquemas.actualizarUsuario ya revisó que venga el nombre, la contraseña nueva o ambos
export async function actualizarPerfil(req: Request, res: Response) {
  const { nombre_usuario, contrasena_actual, contrasena_nueva } = req.body as Partial<Record<string, string>>;
  const sesion = req.usuario!;
  const cambios: { nombre?: string; contrasenaHash?: string } = {};

  if (nombre_usuario !== undefined) cambios.nombre = nombre_usuario;

  if (contrasena_nueva !== undefined) {
    // req.usuario no trae el hash asi que se busca por correo, ya que es la única función que lo devuelve
    const conHash = await buscarUsuarioPorCorreo(sesion.correoUsuario);
    if (!conHash) return enviarError(res, 401, "NO_AUTENTICADO", "Inicia sesión para continuar");
    // 422 y no 401, para que la app no lo confunda con una sesión vencida lo tome del contrato de la API
    if (!(await verificarContrasena(contrasena_actual!, conHash.contrasenaUsuario))) {
      return enviarError(res, 422, "CONTRASENA_INCORRECTA", "La contraseña actual no es correcta");
    }
    cambios.contrasenaHash = await hashearContrasena(contrasena_nueva);
  }

  const usuario = await actualizarUsuario(sesion.idUsuario, cambios);
  // La cuenta se borró mientras la sesión seguía abierta
  if (!usuario) return enviarError(res, 401, "NO_AUTENTICADO", "Inicia sesión para continuar");
  res.json({ usuario: usuarioRespuesta(usuario) });
}
