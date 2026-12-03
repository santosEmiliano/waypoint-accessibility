// ==========================================  CONTROLADOR AUTH ==========================================

//----------- IMPORTACIONES -----------
import type { Request, Response } from "express";
import { HASH_FALSO, hashearContrasena, verificarContrasena } from "../auth/contrasenas";
import { extraerToken } from "../auth/middleware";
import {
  crearRegistrosPendientes,
  ESPERA_REENVIO_SEGUNDOS,
  generarCodigo,
  VIGENCIA_REGISTRO_SEGUNDOS,
  type RegistrosPendientes,
} from "../auth/registro-pendiente";
import { crearAlmacenRedis } from "../auth/sesiones";
import { cerrarSesion, emitirToken } from "../auth/token";
import {
  actualizarUsuario,
  buscarUsuarioPorCorreo,
  CorreoDuplicadoError,
  crearUsuario,
  type UsuarioPublico,
} from "../db/usuarios";
import { CorreoNoEnviadoError, enviarCodigo } from "../correo";
import { enviarError } from "../errores";
import { obtenerRedis } from "../redis";

//----------- CONSTANTES -----------

const MAX_INTENTOS_LOGIN = 5;
const VENTANA_LOGIN_SEGUNDOS = 15 * 60;

const almacenSesiones = async () => crearAlmacenRedis(await obtenerRedis());
const registrosPendientes = async () => crearRegistrosPendientes(await obtenerRedis());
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

// VERIFICACION DEL CORREO 
// La cuenta no se crea al registrarse: El registro queda pendiente en Redis y se manda un codigo al correo. 
// La cuenta se crea hasta que el usuario escribe el codigo

// Lo que responden el registro y el reenvío
function respuestaCodigoEnviado(correo: string) {
  return {
    mensaje: "Te mandamos un código a tu correo",
    correo_usuario: correo,
    vence_en_segundos: VIGENCIA_REGISTRO_SEGUNDOS,
    reenviar_en_segundos: ESPERA_REENVIO_SEGUNDOS,
  };
}

// 429 si se mandaron demasiados codigos.
function demasiadosCodigos(res: Response, segundos: number) {
  res.set("Retry-After", String(segundos));
  return enviarError(res, 429, "DEMASIADOS_CODIGOS", "Ya te mandamos un código. Espera un momento para pedir otro");
}

// Manda el codigo.
async function mandarCodigo(res: Response, registros: RegistrosPendientes, correo: string, nombre: string, codigo: string) {
  try {
    await enviarCodigo({ correo, nombre, codigo, minutos: VIGENCIA_REGISTRO_SEGUNDOS / 60 });
    return true;
  } catch (error) {
    if (!(error instanceof CorreoNoEnviadoError)) throw error;
    // Motivo
    console.error(error.message);
    await registros.liberarEspera(correo);
    enviarError(res, 503, "CORREO_NO_ENVIADO", "No pudimos mandar el código. Intenta de nuevo en un momento");
    return false;
  }
}

// POST /auth/registro. El cuerpo ya viene validado por esquemas.registro
export async function registrar(req: Request, res: Response) {
  const { nombre_usuario, correo_usuario, contrasena_usuario } = req.body as Record<string, string>;

  // Si el correo ya tiene cuenta, no se manda nada
  if (await buscarUsuarioPorCorreo(correo_usuario)) {
    return enviarError(res, 409, "CORREO_REGISTRADO", "Ya existe una cuenta con ese correo");
  }

  const registros = await registrosPendientes();
  const espera = await registros.reservarEnvio(correo_usuario);
  if (espera !== null) return demasiadosCodigos(res, espera);

  const codigo = generarCodigo();
  await registros.guardar(
    { nombre: nombre_usuario, correo: correo_usuario, contrasenaHash: await hashearContrasena(contrasena_usuario) },
    codigo,
  );
  if (!(await mandarCodigo(res, registros, correo_usuario, nombre_usuario, codigo))) return;

  // 202: Todavía no hay cuenta, se crea al verificar el codigo
  res.status(202).json(respuestaCodigoEnviado(correo_usuario));
}

// POST /auth/verificar. Con el codigo correcto crea la cuenta y entra directo.
export async function verificarCorreo(req: Request, res: Response) {
  const { correo_usuario, codigo } = req.body as Record<string, string>;

  const resultado = await (await registrosPendientes()).verificar(correo_usuario, codigo);
  if (resultado.estado === "incorrecto") {
    return res.status(422).json({
      error: {
        codigo: "CODIGO_INCORRECTO",
        mensaje: "El código no es correcto",
        intentos_restantes: resultado.intentosRestantes,
      },
    });
  }
  if (resultado.estado === "agotado") {
    return enviarError(res, 422, "CODIGO_VENCIDO", "Se acabaron los intentos. Regístrate de nuevo");
  }
  if (resultado.estado === "vencido") {
    return enviarError(res, 422, "CODIGO_VENCIDO", "El código venció o ya se usó. Regístrate de nuevo");
  }

  let usuario: UsuarioPublico;
  try {
    usuario = await crearUsuario(resultado.datos);
  } catch (error) {
    // Alguien creo una cuenta con ese correo mientras este registro estaba pendiente
    if (error instanceof CorreoDuplicadoError) {
      return enviarError(res, 409, "CORREO_REGISTRADO", error.message);
    }
    throw error;
  }

  // Entra directo, sin pedir el login otra vez
  const token = await emitirToken(await almacenSesiones(), usuario.idUsuario);
  res.status(201).json({ token, usuario: usuarioRespuesta(usuario) });
}

// POST /auth/reenviar-codigo. Manda un codigo nuevo
export async function reenviarCodigo(req: Request, res: Response) {
  const { correo_usuario } = req.body as Record<string, string>;
  const registros = await registrosPendientes();

  // Sin registro pendiente no manda el codigo
  const nombre = await registros.obtenerNombre(correo_usuario);
  if (nombre === null) {
    return enviarError(res, 422, "CODIGO_VENCIDO", "No hay un registro pendiente con ese correo. Regístrate de nuevo");
  }

  const espera = await registros.reservarEnvio(correo_usuario);
  if (espera !== null) return demasiadosCodigos(res, espera);

  const codigo = generarCodigo();
  if (!(await registros.reemplazarCodigo(correo_usuario, codigo))) {
    return enviarError(res, 422, "CODIGO_VENCIDO", "No hay un registro pendiente con ese correo. Regístrate de nuevo");
  }
  if (!(await mandarCodigo(res, registros, correo_usuario, nombre, codigo))) return;

  res.status(202).json(respuestaCodigoEnviado(correo_usuario));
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
