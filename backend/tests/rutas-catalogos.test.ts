// Rutas de los catálogos (#31) con la app real. Sin BD ni Redis: se simulan las funciones de la BD y las sesiones
import request from "supertest";
import { beforeAll, beforeEach, describe, expect, it, vi } from "vitest";
import { crearAlmacenMemoria } from "../src/auth/sesiones";
import { emitirToken } from "../src/auth/token";
import type { UsuarioPublico } from "../src/db/usuarios";

const bd = vi.hoisted(() => ({ listarCategorias: vi.fn(), buscarUsuarioPorId: vi.fn() }));

vi.mock("../src/db/categorias", async (importOriginal) => ({
  ...(await importOriginal<typeof import("../src/db/categorias")>()),
  listarCategorias: bd.listarCategorias,
}));
vi.mock("../src/db/usuarios", async (importOriginal) => ({
  ...(await importOriginal<typeof import("../src/db/usuarios")>()),
  buscarUsuarioPorId: bd.buscarUsuarioPorId,
}));
vi.mock("../src/redis", () => ({ obtenerRedis: async () => ({}) }));
vi.mock("../src/auth/sesiones", async (importOriginal) => ({
  ...(await importOriginal<typeof import("../src/auth/sesiones")>()),
  crearAlmacenRedis: () => almacen,
}));

const { default: app } = await import("../src/app");

let almacen = crearAlmacenMemoria();

const ana: UsuarioPublico = {
  idUsuario: 5,
  nombreUsuario: "Ana López",
  correoUsuario: "ana@ejemplo.com",
  creacionUsuario: new Date("2026-11-19T18:30:00Z"),
  rol: { idRol: 1, nombreRol: "usuario" },
};

let autorizacion: Record<string, string>;

beforeAll(() => {
  process.env.JWT_SECRET = "secreto-de-pruebas-0123456789";
});

beforeEach(async () => {
  almacen = crearAlmacenMemoria();
  bd.listarCategorias.mockReset();
  bd.buscarUsuarioPorId.mockResolvedValue(ana);
  autorizacion = { Authorization: `Bearer ${await emitirToken(almacen, ana.idUsuario)}` };
});

describe("GET /categorias", () => {
  beforeEach(() => {
    // Como las devuelve la BD: en orden alfabético
    bd.listarCategorias.mockResolvedValue([
      { idCategoria: 2, nombreCategoria: "Elevadores" },
      { idCategoria: 8, nombreCategoria: "Otro" },
      { idCategoria: 1, nombreCategoria: "Rampas y accesos" },
    ]);
  });

  it("responde 200 con las categorías por id, como pide el contrato", async () => {
    const res = await request(app).get("/categorias").set(autorizacion);

    expect(res.status).toBe(200);
    expect(res.body).toEqual({
      categorias: [
        { id_categoria: 1, nombre_categoria: "Rampas y accesos" },
        { id_categoria: 2, nombre_categoria: "Elevadores" },
        { id_categoria: 8, nombre_categoria: "Otro" },
      ],
    });
  });

  it("responde 401 NO_AUTENTICADO sin token, sin llegar a la BD", async () => {
    const res = await request(app).get("/categorias");

    expect(res.status).toBe(401);
    expect(res.body.error.codigo).toBe("NO_AUTENTICADO");
    expect(bd.listarCategorias).not.toHaveBeenCalled();
  });
});

describe("las rutas sin prefijo de los catálogos", () => {
  it("no le piden token a las demás rutas", async () => {
    expect((await request(app).get("/health")).status).toBe(200);
    expect((await request(app).get("/no-existe")).body.error.codigo).toBe("RUTA_NO_ENCONTRADA");
  });
});
