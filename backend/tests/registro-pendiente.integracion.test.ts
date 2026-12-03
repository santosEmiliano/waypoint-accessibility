// Registro pendiente de la verificación del correo (#140) contra Redis REAL: lo que importa aquí es
// cómo se comporta Redis (que las claves venzan, que los contadores y el script sean atómicos).
// Cada prueba usa correos únicos y al final se borran sus claves. Si Redis no está, se saltan solas.
import { afterAll, describe, expect, it } from "vitest";
import {
  crearRegistrosPendientes,
  generarCodigo,
  MAX_CODIGOS_HORA,
  MAX_INTENTOS_CODIGO,
  protegerCodigo,
} from "../src/auth/registro-pendiente";
import { cerrarRedis, obtenerRedis } from "../src/redis";

// El código se firma con JWT_SECRET; si el .env no lo trae, uno de prueba
process.env.JWT_SECRET ||= "secreto-solo-para-las-pruebas-123";

async function hayRedis(): Promise<boolean> {
  try {
    return (await (await obtenerRedis()).ping()) === "PONG";
  } catch {
    return false;
  }
}

const disponible = await hayRedis();
const marca = `prueba-pendiente-${Date.now()}`;
const usados: string[] = [];

// Un correo distinto por prueba, para que no se pisen
function correoNuevo(): string {
  const correo = `${marca}-${usados.length}@prueba.test`;
  usados.push(correo);
  return correo;
}

const datos = (correo: string) => ({ nombre: "Ana López", correo, contrasenaHash: "$2b$12$hashdeprueba" });

afterAll(async () => {
  if (disponible) {
    const redis = await obtenerRedis();
    for (const correo of usados) {
      await redis.del([`registro:${correo}`, `espera-codigo:${correo}`, `envios-codigo:${correo}`]);
    }
  }
  await cerrarRedis();
});

describe("generarCodigo y protegerCodigo", () => {
  it("el código siempre tiene 6 dígitos, también los que empiezan con cero", () => {
    for (let i = 0; i < 2000; i++) expect(generarCodigo()).toMatch(/^\d{6}$/);
  });

  it("el mismo código protegido con otro correo da otra firma", () => {
    expect(protegerCodigo("a@x.com", "123456")).not.toBe(protegerCodigo("b@x.com", "123456"));
    expect(protegerCodigo("a@x.com", "123456")).toMatch(/^[0-9a-f]{64}$/);
  });
});

describe.skipIf(!disponible)("registro pendiente con Redis real", () => {
  const pendientes = async () => crearRegistrosPendientes(await obtenerRedis());

  it("guarda el registro por 10 minutos y sin el código a la vista", async () => {
    const correo = correoNuevo();
    await (await pendientes()).guardar(datos(correo), "042817");

    const redis = await obtenerRedis();
    const guardado = await redis.hGetAll(`registro:${correo}`);
    expect(guardado.nombre).toBe("Ana López");
    expect(guardado.intentos).toBe("0");
    expect(guardado.codigo).not.toContain("042817");
    expect(guardado.codigo).toBe(protegerCodigo(correo, "042817"));
    const ttl = await redis.ttl(`registro:${correo}`);
    expect(ttl).toBeGreaterThan(590);
    expect(ttl).toBeLessThanOrEqual(600);
  });

  it("con el código correcto regresa los datos y borra el registro: no sirve dos veces", async () => {
    const correo = correoNuevo();
    const registros = await pendientes();
    await registros.guardar(datos(correo), "042817");

    expect(await registros.verificar(correo, "042817")).toEqual({ estado: "correcto", datos: datos(correo) });
    expect(await registros.verificar(correo, "042817")).toEqual({ estado: "vencido" });
  });

  it("cuenta los intentos fallidos y al 5.º borra el registro, aunque luego llegue el código bueno", async () => {
    const correo = correoNuevo();
    const registros = await pendientes();
    await registros.guardar(datos(correo), "042817");

    for (let restantes = MAX_INTENTOS_CODIGO - 1; restantes >= 1; restantes--) {
      expect(await registros.verificar(correo, "111111")).toEqual({ estado: "incorrecto", intentosRestantes: restantes });
    }
    expect(await registros.verificar(correo, "111111")).toEqual({ estado: "agotado" });
    expect(await (await obtenerRedis()).exists(`registro:${correo}`)).toBe(0);
    expect(await registros.verificar(correo, "042817")).toEqual({ estado: "vencido" });
  });

  it("sin registro pendiente responde vencido y no crea ninguna clave", async () => {
    const correo = correoNuevo();

    expect(await (await pendientes()).verificar(correo, "042817")).toEqual({ estado: "vencido" });
    expect(await (await obtenerRedis()).exists(`registro:${correo}`)).toBe(0);
  });

  it("dos verificaciones al mismo tiempo con el código bueno: solo una crea la cuenta", async () => {
    const correo = correoNuevo();
    const registros = await pendientes();
    await registros.guardar(datos(correo), "042817");

    const resultados = await Promise.all([registros.verificar(correo, "042817"), registros.verificar(correo, "042817")]);

    expect(resultados.filter((r) => r.estado === "correcto")).toHaveLength(1);
    expect(resultados.filter((r) => r.estado === "vencido")).toHaveLength(1);
  });

  it("registrarse otra vez reemplaza el registro: el código anterior ya no sirve y los intentos vuelven a cero", async () => {
    const correo = correoNuevo();
    const registros = await pendientes();
    await registros.guardar(datos(correo), "042817");
    await registros.verificar(correo, "111111");

    await registros.guardar({ ...datos(correo), nombre: "Ana María" }, "555555");

    expect(await registros.verificar(correo, "042817")).toEqual({
      estado: "incorrecto",
      intentosRestantes: MAX_INTENTOS_CODIGO - 1,
    });
    expect(await registros.verificar(correo, "555555")).toEqual({
      estado: "correcto",
      datos: { ...datos(correo), nombre: "Ana María" },
    });
  });

  it("reemplazarCodigo cambia el código y renueva los 10 minutos", async () => {
    const correo = correoNuevo();
    const registros = await pendientes();
    const redis = await obtenerRedis();
    await registros.guardar(datos(correo), "042817");
    await redis.expire(`registro:${correo}`, 30);

    expect(await registros.reemplazarCodigo(correo, "555555")).toBe(true);
    expect(await redis.ttl(`registro:${correo}`)).toBeGreaterThan(590);
    expect(await registros.obtenerNombre(correo)).toBe("Ana López");
    expect(await registros.verificar(correo, "042817")).toMatchObject({ estado: "incorrecto" });
    expect(await registros.verificar(correo, "555555")).toMatchObject({ estado: "correcto" });
  });

  it("reemplazarCodigo sin registro pendiente responde false y no crea nada", async () => {
    const correo = correoNuevo();

    expect(await (await pendientes()).reemplazarCodigo(correo, "555555")).toBe(false);
    expect(await (await obtenerRedis()).exists(`registro:${correo}`)).toBe(0);
    expect(await (await pendientes()).obtenerNombre(correo)).toBeNull();
  });

  it("no deja mandar otro código antes de 60 s, y liberarEspera lo permite de nuevo", async () => {
    const correo = correoNuevo();
    const registros = await pendientes();

    expect(await registros.reservarEnvio(correo)).toBeNull();
    const espera = await registros.reservarEnvio(correo);
    expect(espera).toBeGreaterThan(50);
    expect(espera).toBeLessThanOrEqual(60);

    await registros.liberarEspera(correo);
    expect(await registros.reservarEnvio(correo)).toBeNull();
  });

  it("no deja mandar más de 5 códigos en una hora al mismo correo", async () => {
    const correo = correoNuevo();
    const registros = await pendientes();
    const redis = await obtenerRedis();

    for (let i = 0; i < MAX_CODIGOS_HORA; i++) {
      expect(await registros.reservarEnvio(correo)).toBeNull();
      // Se salta la espera de 60 s para llegar al límite de la hora
      await redis.del(`espera-codigo:${correo}`);
    }
    const espera = await registros.reservarEnvio(correo);
    expect(espera).toBeGreaterThan(3500);
    expect(espera).toBeLessThanOrEqual(3600);
  });
});
