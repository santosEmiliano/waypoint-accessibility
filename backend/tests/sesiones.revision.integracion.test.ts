// Sesiones contra Redis REAL y el `autenticar` real (Redis + BD), sin dobles: tests/auth.test.ts y
// tests/cadena-middlewares.test.ts prueban lo mismo con sesiones en memoria y usuarios falsos.
// Redis se alcanza a través de un proxy TCP local: cerrarlo simula que Redis se cae, sin tocar el
// contenedor. Cada prueba borra las sesiones y las cuentas que crea.
// Si Redis o la BD no están disponibles se saltan solas.
import net from "node:net";
import express, { type NextFunction, type Request, type Response } from "express";
import { createClient } from "redis";
import request from "supertest";
import { afterAll, beforeAll, describe, expect, it, vi } from "vitest";
import { autenticar, requerirRol } from "../src/auth/middleware";
import { crearAlmacenRedis, type AlmacenSesiones } from "../src/auth/sesiones";
import { cerrarSesion, emitirToken, leerToken } from "../src/auth/token";
import { prisma } from "../src/db/prisma";
import { cerrarRedis, obtenerRedis } from "../src/redis";

// La URL real se lee antes de que la prueba la cambie por la del proxy (src/redis.ts ya cargó el .env)
const urlRedis = process.env.REDIS_URL;

async function hayBd(): Promise<boolean> {
  try {
    await prisma.$queryRaw`SELECT 1`;
    return (await prisma.rol.count()) >= 2;
  } catch {
    return false;
  }
}

async function hayRedis(): Promise<boolean> {
  if (!urlRedis) return false;
  const cliente = createClient({ url: urlRedis, socket: { connectTimeout: 1000, reconnectStrategy: false } });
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

const disponible = (await hayBd()) && (await hayRedis());
const marca = `prueba-sesiones-revision-${Date.now()}`;

// Borra lo que creó este archivo. Primero lee los ids (una lectura normal no bloquea nada) y luego
// borra por llave primaria: un DELETE con LIKE recorre el índice y bloquea filas de las otras pruebas
// que corren en paralelo, y MySQL lo corta como deadlock. Si aun así hay uno (P2034), lo reintenta.
async function reintentar(paso: () => Promise<unknown>) {
  for (let intento = 1; ; intento++) {
    try {
      await paso();
      return;
    } catch (error) {
      if ((error as { code?: unknown }).code !== "P2034" || intento === 3) throw error;
      await new Promise((resolve) => setTimeout(resolve, 100 * intento));
    }
  }
}

async function limpiarPorCorreo(prefijo: string) {
  const usuarios = await prisma.usuario.findMany({ where: { correoUsuario: { startsWith: prefijo } }, select: { idUsuario: true } });
  const idsUsuarios = usuarios.map((usuario) => usuario.idUsuario);
  if (idsUsuarios.length === 0) return;
  const reportes = await prisma.reporte.findMany({ where: { idUsuario: { in: idsUsuarios } }, select: { idReporte: true } });
  const idsReportes = reportes.map((reporte) => reporte.idReporte);
  const [evidencias, historial] = await Promise.all([
    prisma.evidencia.findMany({ where: { idReporte: { in: idsReportes } }, select: { idEvidencia: true } }),
    prisma.historial.findMany({ where: { idReporte: { in: idsReportes } }, select: { idHistorial: true } }),
  ]);
  await reintentar(() => prisma.evidencia.deleteMany({ where: { idEvidencia: { in: evidencias.map((fila) => fila.idEvidencia) } } }));
  await reintentar(() => prisma.historial.deleteMany({ where: { idHistorial: { in: historial.map((fila) => fila.idHistorial) } } }));
  await reintentar(() => prisma.reporte.deleteMany({ where: { idReporte: { in: idsReportes } } }));
  await reintentar(() => prisma.usuario.deleteMany({ where: { idUsuario: { in: idsUsuarios } } }));
}

// Reenvía cada conexión al Redis real. `cerrar` corta las conexiones y deja de escuchar;
// `abrir` vuelve a escuchar en el mismo puerto.
function crearProxy(destino: URL) {
  const conexiones = new Set<net.Socket>();
  let servidor: net.Server | undefined;
  let puerto = 0;
  return {
    get puerto() {
      return puerto;
    },
    get abierto() {
      return servidor !== undefined;
    },
    abrir: () =>
      new Promise<void>((resolve, reject) => {
        const nuevo = net.createServer((entrada) => {
          const salida = net.connect(Number(destino.port || 6379), destino.hostname);
          for (const socket of [entrada, salida]) {
            conexiones.add(socket);
            socket.on("error", () => {});
            socket.on("close", () => conexiones.delete(socket));
          }
          entrada.pipe(salida).pipe(entrada);
        });
        nuevo.once("error", reject);
        nuevo.listen(puerto, "127.0.0.1", () => {
          servidor = nuevo;
          puerto = (nuevo.address() as net.AddressInfo).port;
          resolve();
        });
      }),
    cerrar: () =>
      new Promise<void>((resolve) => {
        const actual = servidor;
        servidor = undefined;
        for (const socket of conexiones) socket.destroy();
        if (!actual) return resolve();
        actual.close(() => resolve());
      }),
  };
}

const conTope = <T,>(promesa: Promise<T>, ms: number) =>
  Promise.race([promesa, new Promise<"tope">((resolve) => setTimeout(() => resolve("tope"), ms))]);

describe.skipIf(!disponible)("sesiones con Redis y BD reales", () => {
  const proxy = crearProxy(new URL(urlRedis ?? "redis://127.0.0.1:6379"));
  const sesiones: string[] = [];
  let almacen: AlmacenSesiones;
  let cliente: Awaited<ReturnType<typeof obtenerRedis>>;
  let idRolUsuario: number;
  let idRolOperador: number;
  let idUsuario: number;

  const clave = (idSesion: string) => `sesion:${idSesion}`;
  const nuevaSesion = (sufijo: string) => {
    const idSesion = `${marca}-${sufijo}`;
    sesiones.push(idSesion);
    return idSesion;
  };
  const emitir = async (id = idUsuario) => {
    const token = await emitirToken(almacen, id);
    sesiones.push(leerToken(token)!.idSesion);
    return `Bearer ${token}`;
  };

  function crearApp() {
    const app = express();
    app.get("/protegida", autenticar, (req, res) => {
      res.json({ usuario: req.usuario });
    });
    app.get("/operador", autenticar, requerirRol("operador"), (_req, res) => {
      res.json({ ok: true });
    });
    // El mismo manejador de errores que src/app.ts (sin el log)
    app.use((_error: Error, _req: Request, res: Response, _next: NextFunction) => {
      res.status(500).json({ error: { codigo: "ERROR_INTERNO", mensaje: "Ocurrió un error en el servidor" } });
    });
    return app;
  }

  beforeAll(async () => {
    process.env.JWT_SECRET = "secreto-de-pruebas-0123456789";
    process.env.JWT_EXPIRES_IN = "8h";

    await proxy.abrir();
    const porElProxy = new URL(urlRedis!);
    porElProxy.hostname = "127.0.0.1";
    porElProxy.port = String(proxy.puerto);
    process.env.REDIS_URL = porElProxy.href;
    cliente = await obtenerRedis();
    almacen = crearAlmacenRedis(cliente);

    [idRolUsuario, idRolOperador] = await Promise.all(
      ["usuario", "operador"].map(async (nombreRol) => (await prisma.rol.findUniqueOrThrow({ where: { nombreRol } })).idRol),
    );
    idUsuario = (
      await prisma.usuario.create({
        data: { nombreUsuario: "Sesiones", correoUsuario: `${marca}@prueba.test`, contrasenaUsuario: "x", idRol: idRolUsuario },
      })
    ).idUsuario;
  });

  afterAll(async () => {
    if (!proxy.abierto) await proxy.abrir();
    if (almacen) for (const idSesion of sesiones) await conTope(almacen.borrar(idSesion), 3000);
    await conTope(cerrarRedis(), 3000);
    await proxy.cerrar();
    await limpiarPorCorreo(marca);
    await prisma.$disconnect();
  });

  describe("crearAlmacenRedis", () => {
    it("guarda la sesion con vencimiento, la encuentra y al borrarla deja de existir", async () => {
      const idSesion = nuevaSesion("a");
      await almacen.guardar(idSesion, idUsuario, 120);
      expect(await almacen.existe(idSesion, idUsuario)).toBe(true);
      expect(await cliente.get(clave(idSesion))).toBe(String(idUsuario));
      const ttl = await cliente.ttl(clave(idSesion));
      expect(ttl).toBeGreaterThan(0);
      expect(ttl).toBeLessThanOrEqual(120);

      await almacen.borrar(idSesion);
      expect(await almacen.existe(idSesion, idUsuario)).toBe(false);
    });

    it("el vencimiento se redondea hacia arriba y nunca es menor a 1 s, y Redis la borra sola al vencer", async () => {
      const casos = [nuevaSesion("b"), nuevaSesion("c"), nuevaSesion("d")];
      await almacen.guardar(casos[0], idUsuario, 0.2);
      await almacen.guardar(casos[1], idUsuario, 0);
      await almacen.guardar(casos[2], idUsuario, -5);
      for (const idSesion of casos) expect(await cliente.ttl(clave(idSesion))).toBe(1);

      await new Promise((resolve) => setTimeout(resolve, 1500));
      for (const idSesion of casos) expect(await almacen.existe(idSesion, idUsuario)).toBe(false);
    });

    it("borrar una sesion que no existe no falla", async () => {
      await expect(almacen.borrar(nuevaSesion("nunca-existio"))).resolves.toBeUndefined();
    });
  });

  describe("autenticar real", () => {
    it("un token emitido entra, el usuario sale de la BD sin el hash y el rol se lee en cada peticion", async () => {
      const token = await emitir();
      const res = await request(crearApp()).get("/protegida").set("Authorization", token);
      expect(res.status).toBe(200);
      expect(res.body.usuario).toMatchObject({ idUsuario, rol: { nombreRol: "usuario" } });
      expect(JSON.stringify(res.body).toLowerCase()).not.toContain("contrasena");

      expect((await request(crearApp()).get("/operador").set("Authorization", token)).status).toBe(403);
      // Lo suben a operador en la BD: con el mismo token ya entra, sin volver a iniciar sesión
      await prisma.usuario.update({ where: { idUsuario }, data: { idRol: idRolOperador } });
      try {
        expect((await request(crearApp()).get("/operador").set("Authorization", token)).status).toBe(200);
      } finally {
        await prisma.usuario.update({ where: { idUsuario }, data: { idRol: idRolUsuario } });
      }
    });

    it("despues de cerrarSesion el token deja de servir aunque no haya vencido", async () => {
      const token = await emitir();
      expect((await request(crearApp()).get("/protegida").set("Authorization", token)).status).toBe(200);
      await cerrarSesion(almacen, token.slice("Bearer ".length));
      expect(await cliente.exists(clave(leerToken(token.slice("Bearer ".length))!.idSesion))).toBe(0);
      expect((await request(crearApp()).get("/protegida").set("Authorization", token)).status).toBe(401);
    });

    it("si la sesion desaparece de Redis (vence o la borran) el token responde 401", async () => {
      const token = await emitir();
      await cliente.del(clave(leerToken(token.slice("Bearer ".length))!.idSesion));
      const res = await request(crearApp()).get("/protegida").set("Authorization", token);
      expect(res.status).toBe(401);
      expect(res.body.error.codigo).toBe("NO_AUTENTICADO");
    });

    it("si la cuenta se borra de la BD el token responde 401", async () => {
      const otro = await prisma.usuario.create({
        data: { nombreUsuario: "Se va", correoUsuario: `${marca}-se-va@prueba.test`, contrasenaUsuario: "x", idRol: idRolUsuario },
      });
      const token = await emitir(otro.idUsuario);
      await prisma.usuario.delete({ where: { idUsuario: otro.idUsuario } });
      expect((await request(crearApp()).get("/protegida").set("Authorization", token)).status).toBe(401);
    });
  });

  describe("si Redis se cae con la app andando", () => {
    it(
      "responde 500 ERROR_INTERNO (no 401) en pocos segundos, y cuando Redis vuelve la misma sesion sigue funcionando",
      async () => {
        const token = await emitir();
        expect((await request(crearApp()).get("/protegida").set("Authorization", token)).status).toBe(200);
        // El cliente escribe cada reintento en la consola; aquí solo ensuciaría la salida
        const consola = vi.spyOn(console, "error").mockImplementation(() => {});
        try {
          await proxy.cerrar();
          const caida = await conTope(request(crearApp()).get("/protegida").set("Authorization", token), 10_000);
          expect(caida).not.toBe("tope");
          if (caida !== "tope") {
            expect(caida.status).toBe(500);
            expect(caida.body.error.codigo).toBe("ERROR_INTERNO");
          }

          await proxy.abrir();
          let estado = 0;
          for (const limite = Date.now() + 10_000; Date.now() < limite && estado !== 200; ) {
            const res = await conTope(request(crearApp()).get("/protegida").set("Authorization", token), 3000);
            estado = res === "tope" ? 0 : res.status;
            if (estado !== 200) await new Promise((resolve) => setTimeout(resolve, 300));
          }
          expect(estado).toBe(200);
        } finally {
          if (!proxy.abierto) await proxy.abrir();
          consola.mockRestore();
        }
      },
      40_000,
    );
  });
});
