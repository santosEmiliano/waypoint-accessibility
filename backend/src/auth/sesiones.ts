// Sesiones activas. Un token solo sirve mientras su sesión exista aquí: cerrar sesión la borra,
// y así el token deja de funcionar aunque no haya vencido.
import type { RedisClientType } from "redis";

export interface AlmacenSesiones {
  guardar(idSesion: string, idUsuario: number, segundos: number): Promise<void>;
  // true solo si la sesión existe y es de ese usuario. Revisar solo que exista dejaría usar el id de
  // una sesión propia en un token con el id de otro usuario.
  existe(idSesion: string, idUsuario: number): Promise<boolean>;
  borrar(idSesion: string): Promise<void>;
  // Cierra todas las sesiones del usuario menos `conservar` (la del que hace el cambio). Es para
  // cuando cambia su contraseña: si alguien más tenía su sesión abierta, la pierde.
  cerrarDeUsuario(idUsuario: number, conservar?: string): Promise<void>;
}

const prefijo = (idSesion: string) => `sesion:${idSesion}`;
// Ids de las sesiones de cada usuario, para poder cerrarlas todas sin recorrer Redis completo
const prefijoUsuario = (idUsuario: number) => `sesiones-usuario:${idUsuario}`;

export function crearAlmacenRedis(cliente: RedisClientType): AlmacenSesiones {
  return {
    async guardar(idSesion, idUsuario, segundos) {
      const vigencia = Math.max(1, Math.ceil(segundos));
      const lista = prefijoUsuario(idUsuario);
      // Todo junto (MULTI): o se guarda la sesión y queda en la lista del usuario, o nada.
      // EX hace que Redis la borre sola cuando vence el token. La lista vence con la sesión más
      // nueva: NX le pone vigencia la primera vez y GT solo la alarga, nunca la acorta.
      await cliente
        .multi()
        .set(prefijo(idSesion), String(idUsuario), { EX: vigencia })
        .sAdd(lista, idSesion)
        .expire(lista, vigencia, "NX")
        .expire(lista, vigencia, "GT")
        .exec();
    },
    async existe(idSesion, idUsuario) {
      return (await cliente.get(prefijo(idSesion))) === String(idUsuario);
    },
    async borrar(idSesion) {
      // Se queda en la lista del usuario: cerrarDeUsuario la borraría otra vez sin problema, y la
      // lista vence sola
      await cliente.del(prefijo(idSesion));
    },
    async cerrarDeUsuario(idUsuario, conservar) {
      const lista = prefijoUsuario(idUsuario);
      const otras = (await cliente.sMembers(lista)).filter((idSesion) => idSesion !== conservar);
      if (otras.length === 0) return;
      await cliente
        .multi()
        .del(otras.map(prefijo))
        .sRem(lista, otras)
        .exec();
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
    async cerrarDeUsuario(idUsuario, conservar) {
      for (const [idSesion, sesion] of sesiones) {
        if (sesion.idUsuario === idUsuario && idSesion !== conservar) sesiones.delete(idSesion);
      }
    },
    tamano: () => sesiones.size,
  };
}
