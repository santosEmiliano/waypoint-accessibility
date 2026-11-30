// Cerrar todas las sesiones de un usuario menos la actual (para cuando cambia su contraseña).
// Se prueba con el almacén en memoria y con Redis real; si Redis no está levantado, esa parte se salta.
import { createClient, type RedisClientType } from "redis";
import { afterAll, beforeAll, describe, expect, it } from "vitest";
import { crearAlmacenMemoria, crearAlmacenRedis, type AlmacenSesiones } from "../src/auth/sesiones";
import { cerrarOtrasSesiones, emitirToken, leerToken } from "../src/auth/token";
import { cerrarRedis, obtenerRedis } from "../src/redis";

const SECRETO = "secreto-de-prueba-de-sesiones-usuario";

async function hayRedis(): Promise<boolean> {
  const url = process.env.REDIS_URL;
  if (!url) return false;
  const cliente = createClient({ url, socket: { connectTimeout: 1000, reconnectStrategy: false } });
  cliente.on("error", () => {});
  try {
    await cliente.connect();
    return (await cliente.ping()) === "PONG";
  } catch {
    return false;
  } finally {
    try {
      cliente.destroy();
    } catch {
      // ya estaba cerrado
    }
  }
}

// Ids de usuario que no choquen con los de otras pruebas que corren al mismo tiempo
const base = 900_000_000 + Math.floor(Math.random() * 1_000_000);

// Las mismas pruebas para los dos almacenes
function pruebasDeAlmacen(nuevoAlmacen: () => AlmacenSesiones) {
  it("cierra las demás sesiones del usuario y deja abierta la que se indica", async () => {
    const almacen = nuevoAlmacen();
    await almacen.guardar("a", base + 1, 60);
    await almacen.guardar("b", base + 1, 60);
    await almacen.guardar("c", base + 1, 60);

    await almacen.cerrarDeUsuario(base + 1, "b");

    expect(await almacen.existe("a", base + 1)).toBe(false);
    expect(await almacen.existe("b", base + 1)).toBe(true);
    expect(await almacen.existe("c", base + 1)).toBe(false);
  });

  it("no toca las sesiones de otros usuarios", async () => {
    const almacen = nuevoAlmacen();
    await almacen.guardar("d", base + 2, 60);
    await almacen.guardar("e", base + 3, 60);

    await almacen.cerrarDeUsuario(base + 2);

    expect(await almacen.existe("d", base + 2)).toBe(false);
    expect(await almacen.existe("e", base + 3)).toBe(true);
  });

  it("sin sesiones abiertas no falla", async () => {
    await expect(nuevoAlmacen().cerrarDeUsuario(base + 4, "x")).resolves.toBeUndefined();
  });

  it("con una sesión ya cerrada por logout tampoco falla, y el usuario puede volver a entrar", async () => {
    const almacen = nuevoAlmacen();
    await almacen.guardar("f", base + 5, 60);
    await almacen.borrar("f");
    await almacen.cerrarDeUsuario(base + 5);

    await almacen.guardar("g", base + 5, 60);
    expect(await almacen.existe("g", base + 5)).toBe(true);
  });
}

describe("cerrarDeUsuario en memoria", () => {
  pruebasDeAlmacen(() => crearAlmacenMemoria());
});

describe("cerrarOtrasSesiones", () => {
  let secretoAnterior: string | undefined;
  beforeAll(() => {
    secretoAnterior = process.env.JWT_SECRET;
    process.env.JWT_SECRET = SECRETO;
  });
  afterAll(() => {
    process.env.JWT_SECRET = secretoAnterior;
  });

  it("deja dentro al dueño del token y saca a sus otros dispositivos", async () => {
    const almacen = crearAlmacenMemoria();
    const celular = await emitirToken(almacen, base + 6);
    const compu = await emitirToken(almacen, base + 6);
    const otro = await emitirToken(almacen, base + 7);

    await cerrarOtrasSesiones(almacen, celular);

    const sigue = (token: string) => {
      const datos = leerToken(token)!;
      return almacen.existe(datos.idSesion, datos.idUsuario);
    };
    expect(await sigue(celular)).toBe(true);
    expect(await sigue(compu)).toBe(false);
    expect(await sigue(otro)).toBe(true);
  });

  it("con un token que no sirve no hace nada", async () => {
    const almacen = crearAlmacenMemoria();
    await almacen.guardar("h", base + 8, 60);
    await cerrarOtrasSesiones(almacen, "no-es-un-token");
    expect(almacen.tamano()).toBe(1);
  });
});

const disponible = await hayRedis();

describe.skipIf(!disponible)("cerrarDeUsuario con Redis real", () => {
  let cliente: RedisClientType;

  beforeAll(async () => {
    cliente = await obtenerRedis();
  });

  afterAll(async () => {
    const claves = [
      ...Array.from({ length: 9 }, (_, i) => `sesiones-usuario:${base + i + 1}`),
      ...["a", "b", "c", "d", "e", "f", "g"].map((id) => `sesion:${base}-${id}`),
    ];
    await cliente.del(claves);
    await cerrarRedis();
  });

  // Los ids de sesión llevan `base` para no pisar sesiones reales de otras pruebas
  function almacenConIdsUnicos(): AlmacenSesiones {
    const real = crearAlmacenRedis(cliente);
    const id = (idSesion: string) => `${base}-${idSesion}`;
    return {
      guardar: (idSesion, idUsuario, segundos) => real.guardar(id(idSesion), idUsuario, segundos),
      existe: (idSesion, idUsuario) => real.existe(id(idSesion), idUsuario),
      borrar: (idSesion) => real.borrar(id(idSesion)),
      cerrarDeUsuario: (idUsuario, conservar) =>
        real.cerrarDeUsuario(idUsuario, conservar === undefined ? undefined : id(conservar)),
    };
  }

  pruebasDeAlmacen(almacenConIdsUnicos);

  it("la lista de sesiones del usuario vence con la sesión más nueva, no con la primera", async () => {
    const almacen = almacenConIdsUnicos();
    await almacen.guardar("a", base + 9, 30);
    await almacen.guardar("b", base + 9, 600);
    await almacen.guardar("c", base + 9, 10);

    const vigencia = await cliente.ttl(`sesiones-usuario:${base + 9}`);
    expect(vigencia).toBeGreaterThan(590);
    expect(vigencia).toBeLessThanOrEqual(600);
  });
});
