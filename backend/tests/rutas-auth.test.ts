// Rutas de /auth (#24) con la app real. Sin BD ni Redis: se simulan db/usuarios y las sesiones
import request from "supertest";
import { beforeAll, beforeEach, describe, expect, it, vi } from "vitest";
import { crearAlmacenMemoria } from "../src/auth/sesiones";
import { leerToken } from "../src/auth/token";
import { CorreoDuplicadoError, type UsuarioPublico } from "../src/db/usuarios";

const bd = vi.hoisted(() => ({ crearUsuario: vi.fn() }));

vi.mock("../src/db/usuarios", async (importOriginal) => ({
  ...(await importOriginal<typeof import("../src/db/usuarios")>()),
  crearUsuario: bd.crearUsuario,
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

const registro = {
  nombre_usuario: "Ana López",
  correo_usuario: "ana@ejemplo.com",
  contrasena_usuario: "una-contraseña-segura",
};

beforeAll(() => {
  process.env.JWT_SECRET = "secreto-de-pruebas-0123456789";
});

beforeEach(() => {
  almacen = crearAlmacenMemoria();
  bd.crearUsuario.mockReset();
});

describe("POST /auth/registro", () => {
  it("responde 201 con el token y el usuario en el formato del contrato", async () => {
    // Aunque la BD devolviera el hash, la respuesta no lo trae
    bd.crearUsuario.mockResolvedValue({ ...ana, contrasenaUsuario: "$2b$12$hash" });

    const res = await request(app).post("/auth/registro").send(registro);

    expect(res.status).toBe(201);
    expect(res.body).toEqual({
      token: expect.any(String),
      usuario: {
        id_usuario: 5,
        nombre_usuario: "Ana López",
        correo_usuario: "ana@ejemplo.com",
        nombre_rol: "usuario",
        creacion_usuario: "2026-11-19T18:30:00.000Z",
      },
    });
    expect(res.text).not.toContain("$2b$");
  });

  it("el token es del usuario nuevo y su sesión queda abierta", async () => {
    bd.crearUsuario.mockResolvedValue(ana);

    const res = await request(app).post("/auth/registro").send(registro);

    expect(leerToken(res.body.token)?.idUsuario).toBe(5);
    expect(almacen.tamano()).toBe(1);
  });

  it("guarda el hash de la contraseña, no la contraseña, e ignora un rol enviado", async () => {
    bd.crearUsuario.mockResolvedValue(ana);

    await request(app).post("/auth/registro").send({ ...registro, rol: "operador", id_rol: 2 });

    expect(bd.crearUsuario).toHaveBeenCalledOnce();
    const datos = bd.crearUsuario.mock.calls[0]?.[0];
    expect(Object.keys(datos).sort()).toEqual(["contrasenaHash", "correo", "nombre"]);
    expect(datos.contrasenaHash).toMatch(/^\$2[aby]\$12\$/);
    expect(datos.contrasenaHash).not.toContain(registro.contrasena_usuario);
  });

  it("responde 409 CORREO_REGISTRADO si el correo ya tiene cuenta, sin abrir sesión", async () => {
    bd.crearUsuario.mockRejectedValue(new CorreoDuplicadoError());

    const res = await request(app).post("/auth/registro").send(registro);

    expect(res.status).toBe(409);
    expect(res.body).toEqual({
      error: { codigo: "CORREO_REGISTRADO", mensaje: "Ya existe una cuenta con ese correo" },
    });
    expect(almacen.tamano()).toBe(0);
  });

  it("responde 400 VALIDACION si faltan campos, sin llegar a la BD", async () => {
    const res = await request(app).post("/auth/registro").send({ correo_usuario: "no-es-correo" });

    expect(res.status).toBe(400);
    expect(res.body.error.codigo).toBe("VALIDACION");
    expect(Object.keys(res.body.error.campos).sort()).toEqual([
      "contrasena_usuario",
      "correo_usuario",
      "nombre_usuario",
    ]);
    expect(bd.crearUsuario).not.toHaveBeenCalled();
  });
});
