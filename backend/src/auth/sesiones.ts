// Sesiones activas. Un token solo sirve mientras su sesión exista aquí: cerrar sesión la borra,
// y así el token deja de funcionar aunque no haya vencido.
import type { RedisClientType } from "redis";

export interface AlmacenSesiones {
  guardar(idSesion: string, idUsuario: number, segundos: number): Promise<void>;
  // true solo si la sesión existe y es de ese usuario. Revisar solo que exista dejaría usar el id de
  // una sesión propia en un token con el id de otro usuario.
  existe(idSesion: string, idUsuario: number): Promise<boolean>;
  borrar(idSesion: string): Promise<void>;
}

const prefijo = (idSesion: string) => `sesion:${idSesion}`;

export function crearAlmacenRedis(cliente: RedisClientType): AlmacenSesiones {
  return {
    async guardar(idSesion, idUsuario, segundos) {
      // EX hace que Redis la borre sola cuando vence el token
      await cliente.set(prefijo(idSesion), String(idUsuario), { EX: Math.max(1, Math.ceil(segundos)) });
    },
    async existe(idSesion, idUsuario) {
      return (await cliente.get(prefijo(idSesion))) === String(idUsuario);
    },
    async borrar(idSesion) {
      await cliente.del(prefijo(idSesion));
    },
  };
}

// Para pruebas: no necesita Redis
export function crearAlmacenMemoria(ahora: () => number = Date.now): AlmacenSesiones & { tamano(): number } {
  const sesiones = new Map<string, { idUsuario: number; vence: number }>();
  return {
    async guardar(idSesion, idUsuario, segundos) {
      sesiones.set(idSesion, { idUsuario, vence: ahora() + segundos * 1000 });
    },
    async existe(idSesion, idUsuario) {
      const sesion = sesiones.get(idSesion);
      if (sesion === undefined) return false;
      if (sesion.vence <= ahora()) {
        sesiones.delete(idSesion);
        return false;
      }
      return sesion.idUsuario === idUsuario;
    },
    async borrar(idSesion) {
      sesiones.delete(idSesion);
    },
    tamano: () => sesiones.size,
  };
}
