// Middleware que limita cuantas fotos sube cada usuario por hora.
import type { NextFunction, Request, Response } from "express";
import { enviarError } from "../errores";
import { obtenerRedis } from "../redis";

export const MAX_SUBIDAS_HORA = Number(process.env.MAX_SUBIDAS_HORA) || 30;
const VENTANA_SUBIDAS_SEGUNDOS = 60 * 60;

const claveSubidas = (idUsuario: number) => `subidas:${idUsuario}`;

// Cuenta cada intento, no solo los que salen bien, para que tampoco se pueda saturar el servidor mandando fotos invalidas.
// El limite va antes de recibir la foto, para no cargarla en memoria si se rechaza.
export async function limitarSubidas(req: Request, res: Response, next: NextFunction) {
  const redis = await obtenerRedis();
  const clave = claveSubidas(req.usuario!.idUsuario);
  // La hora empieza con la primera subida, las siguientes no la alargan
  await redis.set(clave, "0", { expiration: { type: "EX", value: VENTANA_SUBIDAS_SEGUNDOS }, condition: "NX" });
  if ((await redis.incr(clave)) <= MAX_SUBIDAS_HORA) return next();

  res.set("Retry-After", String(Math.max(1, await redis.ttl(clave))));
  enviarError(res, 429, "DEMASIADAS_SUBIDAS", "Subiste demasiadas fotos. Espera un rato e intenta de nuevo");
}
