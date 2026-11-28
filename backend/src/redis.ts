// Única conexión a Redis (sesiones activas). Se abre la primera vez que se usa,
// para que importar este archivo no falle si Redis no está levantado (por ejemplo en las pruebas).
import { fileURLToPath } from "node:url";
import { config } from "dotenv";
import { createClient, type RedisClientType } from "redis";

config({ path: fileURLToPath(new URL("../../.env", import.meta.url)), quiet: true });

// Cuánto se espera a que Redis acepte la conexión antes de darla por fallida
export const ESPERA_CONEXION_MS = 2000;
// Si Redis se cae después de conectar, se reintenta cada vez más lento, hasta cada 2 s
const ESPERA_MAXIMA_REINTENTO_MS = 2000;

// Se guarda la promesa de la conexión, no el cliente: si llegan varias peticiones mientras se
// conecta, todas esperan la misma conexión en vez de abrir un cliente cada una.
let conexion: Promise<RedisClientType> | undefined;

async function conectar(): Promise<RedisClientType> {
  const url = process.env.REDIS_URL;
  if (!url) throw new Error("Falta REDIS_URL en el .env");

  let conectado = false;
  const nuevo = createClient({
    url,
    // Sin conexión, los comandos fallan al momento (la petición responde 500) en vez de quedarse
    // en una cola esperando a que Redis vuelva, que dejaba la petición colgada.
    disableOfflineQueue: true,
    socket: {
      connectTimeout: ESPERA_CONEXION_MS,
      // Por defecto el cliente reintenta para siempre y `connect()` nunca termina si Redis está abajo.
      // En la primera conexión se rinde al primer fallo (la siguiente petición lo vuelve a intentar);
      // si se cae después de conectar, sigue reintentando en segundo plano.
      reconnectStrategy: (intentos, causa) =>
        conectado ? Math.min(intentos * 100, ESPERA_MAXIMA_REINTENTO_MS) : causa,
    },
  }) as RedisClientType;
  nuevo.on("error", (error) => console.error("Error de Redis:", error.message));
  await nuevo.connect();
  conectado = true;
  return nuevo;
}

export function obtenerRedis(): Promise<RedisClientType> {
  if (!conexion) {
    const pendiente: Promise<RedisClientType> = conectar().then(
      (cliente) => {
        // Si el cliente se cierra por su cuenta, la siguiente petición abre uno nuevo
        // en vez de seguir usando uno cerrado.
        cliente.on("end", () => {
          if (conexion === pendiente) conexion = undefined;
        });
        return cliente;
      },
      (error) => {
        // Si no se pudo conectar, la siguiente petición lo vuelve a intentar
        if (conexion === pendiente) conexion = undefined;
        throw error;
      },
    );
    conexion = pendiente;
  }
  return conexion;
}

export async function cerrarRedis(): Promise<void> {
  const pendiente = conexion;
  conexion = undefined;
  if (pendiente) {
    const cliente = await pendiente.catch(() => undefined);
    // quit espera a que terminen los comandos; si no puede (Redis caído), se corta la conexión
    if (cliente) await cliente.quit().catch(() => cliente.destroy());
  }
}
