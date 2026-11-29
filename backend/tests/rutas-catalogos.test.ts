// Rutas de los catálogos (#31) con la app real. Sin BD ni Redis: se simulan las funciones de la BD y las sesiones
import request from "supertest";
import { beforeAll, beforeEach, describe, expect, it, vi } from "vitest";
import { crearAlmacenMemoria } from "../src/auth/sesiones";
import { emitirToken } from "../src/auth/token";
import type { UsuarioPublico } from "../src/db/usuarios";

const bd = vi.hoisted(() => ({
  listarCategorias: vi.fn(),
  listarEstados: vi.fn(),
  buscarUsuarioPorId: vi.fn(),
}));

vi.mock("../src/db/categorias", async (importOriginal) => ({
  ...(await importOriginal<typeof import("../src/db/categorias")>()),
  listarCategorias: bd.listarCategorias,
  listarEstados: bd.listarEstados,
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
  bd.listarEstados.mockReset();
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

describe("GET /estados", () => {
  it("responde 200 con los 4 estados en el orden que da la BD (por orden_estado)", async () => {
    bd.listarEstados.mockResolvedValue([
      { idEstado: 1, nombreEstado: "Reportado", ordenEstado: 1 },
      { idEstado: 2, nombreEstado: "En análisis", ordenEstado: 2 },
      { idEstado: 3, nombreEstado: "En atención", ordenEstado: 3 },
      { idEstado: 4, nombreEstado: "Resuelto", ordenEstado: 4 },
    ]);

    const res = await request(app).get("/estados").set(autorizacion);

    expect(res.status).toBe(200);
    expect(res.body).toEqual({
      estados: [
        { id_estado: 1, nombre_estado: "Reportado", orden_estado: 1 },
        { id_estado: 2, nombre_estado: "En análisis", orden_estado: 2 },
        { id_estado: 3, nombre_estado: "En atención", orden_estado: 3 },
        { id_estado: 4, nombre_estado: "Resuelto", orden_estado: 4 },
      ],
    });
  });

  it("responde 401 NO_AUTENTICADO sin token, sin llegar a la BD", async () => {
    const res = await request(app).get("/estados");

    expect(res.status).toBe(401);
    expect(res.body.error.codigo).toBe("NO_AUTENTICADO");
    expect(bd.listarEstados).not.toHaveBeenCalled();
  });
});

describe("las rutas sin prefijo de los catálogos", () => {
  it("no le piden token a las demás rutas", async () => {
    expect((await request(app).get("/health")).status).toBe(200);
    expect((await request(app).get("/no-existe")).body.error.codigo).toBe("RUTA_NO_ENCONTRADA");
  });
});
