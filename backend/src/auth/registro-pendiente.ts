// Registro pendiente de la verificación del correo.
import { createHmac, randomInt } from "node:crypto";
import type { RedisClientType } from "redis";
import { leerSecreto } from "./token";

export const VIGENCIA_REGISTRO_SEGUNDOS = 10 * 60;
export const ESPERA_REENVIO_SEGUNDOS = 60;
export const MAX_CODIGOS_HORA = 5;
export const MAX_INTENTOS_CODIGO = 5;
const VENTANA_CODIGOS_SEGUNDOS = 60 * 60;

const claveRegistro = (correo: string) => `registro:${correo}`;
const claveEspera = (correo: string) => `espera-codigo:${correo}`;
const claveEnvios = (correo: string) => `envios-codigo:${correo}`;

export type DatosPendientes = { nombre: string; correo: string; contrasenaHash: string };

export type ResultadoVerificacion =
  | { estado: "correcto"; datos: DatosPendientes }
  | { estado: "incorrecto"; intentosRestantes: number }
  // No hay registro pendiente: Vencio, ya se uso o nunca existio
  | { estado: "vencido" }
  // Se acabaron los intentos: se borro el registro pendiente
  | { estado: "agotado" };

// 6 digitos al azar con el generador seguro de Node
export function generarCodigo(): string {
  return randomInt(0, 1_000_000).toString().padStart(6, "0");
}

// El codigo no se guarda tal cual: Se firma con el secreto del servidor y el correo, un hash no
// sirve, porque con el hash se puede comparar con redis y un script
export function protegerCodigo(correo: string, codigo: string): string {
  return createHmac("sha256", leerSecreto()).update(`${correo}:${codigo}`).digest("hex");
}

// Compara el código, cuenta el fallo o consume el registro, en un solo paso dentro de Redis.
const SCRIPT_VERIFICAR = `
if redis.call('EXISTS', KEYS[1]) == 0 then return {'vencido'} end
if redis.call('HGET', KEYS[1], 'codigo') == ARGV[1] then
  local datos = redis.call('HMGET', KEYS[1], 'nombre', 'contrasenaHash')
  redis.call('DEL', KEYS[1])
  return {'correcto', datos[1], datos[2]}
end
local intentos = redis.call('HINCRBY', KEYS[1], 'intentos', 1)
if intentos >= tonumber(ARGV[2]) then
  redis.call('DEL', KEYS[1])
  return {'agotado'}
end
return {'incorrecto', tostring(tonumber(ARGV[2]) - intentos)}
`;

export function crearRegistrosPendientes(redis: RedisClientType) {
  return {
    // Reserva un envio de codigo para ese correo. 
    async reservarEnvio(correo: string): Promise<number | null> {
      const espera = claveEspera(correo);
      const libre = await redis.set(espera, "1", {
        expiration: { type: "EX", value: ESPERA_REENVIO_SEGUNDOS },
        condition: "NX",
      });
      if (libre === null) return Math.max(1, await redis.ttl(espera));

      // La hora empieza con el primer codigo
      const envios = claveEnvios(correo);
      await redis.set(envios, "0", { expiration: { type: "EX", value: VENTANA_CODIGOS_SEGUNDOS }, condition: "NX" });
      if ((await redis.incr(envios)) <= MAX_CODIGOS_HORA) return null;
      return Math.max(1, await redis.ttl(envios));
    },

    // Si el correo no se pudo mandar, se quita la espera de 60 s para que la persona pueda intentar de nuevo enseguida. 
    // El envio sigue contando en la hora, para que no se pueda insistir sin limite.
    async liberarEspera(correo: string): Promise<void> {
      await redis.del(claveEspera(correo));
    },

    // Guarda el registro pendiente con su codigo. Si ya había uno para ese correo, lo reemplaza
    async guardar(datos: DatosPendientes, codigo: string): Promise<void> {
      const clave = claveRegistro(datos.correo);
      await redis
        .multi()
        .del(clave)
        .hSet(clave, {
          nombre: datos.nombre,
          contrasenaHash: datos.contrasenaHash,
          codigo: protegerCodigo(datos.correo, codigo),
          intentos: "0",
        })
        .expire(clave, VIGENCIA_REGISTRO_SEGUNDOS)
        .exec();
    },

    // El nombre del registro pendiente, para el correo del reenvio.
    async obtenerNombre(correo: string): Promise<string | null> {
      return (await redis.hGet(claveRegistro(correo), "nombre")) ?? null;
    },

    // Cambia el codigo de un registro pendiente y le da otros 10 minutos.
    async reemplazarCodigo(correo: string, codigo: string): Promise<boolean> {
      const clave = claveRegistro(correo);
      // Solo si existe: HSET sobre una clave vencida crearia un registro sin nombre ni contraseña
      const resultado = await redis.eval(
        `if redis.call('EXISTS', KEYS[1]) == 0 then return 0 end
         redis.call('HSET', KEYS[1], 'codigo', ARGV[1], 'intentos', '0')
         redis.call('EXPIRE', KEYS[1], ARGV[2])
         return 1`,
        { keys: [clave], arguments: [protegerCodigo(correo, codigo), String(VIGENCIA_REGISTRO_SEGUNDOS)] },
      );
      return resultado === 1;
    },

    async verificar(correo: string, codigo: string): Promise<ResultadoVerificacion> {
      const respuesta = (await redis.eval(SCRIPT_VERIFICAR, {
        keys: [claveRegistro(correo)],
        arguments: [protegerCodigo(correo, codigo), String(MAX_INTENTOS_CODIGO)],
      })) as string[];

      switch (respuesta[0]) {
        case "correcto":
          return { estado: "correcto", datos: { nombre: respuesta[1], correo, contrasenaHash: respuesta[2] } };
        case "incorrecto":
          return { estado: "incorrecto", intentosRestantes: Number(respuesta[1]) };
        case "agotado":
          return { estado: "agotado" };
        default:
          return { estado: "vencido" };
      }
    },
  };
}

export type RegistrosPendientes = ReturnType<typeof crearRegistrosPendientes>;
