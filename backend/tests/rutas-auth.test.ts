// Rutas de /auth (#24) con la app real. Sin BD ni Redis: se simulan db/usuarios y las sesiones
import request from "supertest";
import { beforeAll, beforeEach, describe, expect, it, vi } from "vitest";
import { HASH_FALSO, hashearContrasena, verificarContrasena } from "../src/auth/contrasenas";
import { crearAlmacenMemoria } from "../src/auth/sesiones";
import { emitirToken, leerToken } from "../src/auth/token";
import { CorreoDuplicadoError, type UsuarioConHash, type UsuarioPublico } from "../src/db/usuarios";

const bd = vi.hoisted(() => ({ crearUsuario: vi.fn(), buscarUsuarioPorCorreo: vi.fn(),
  buscarUsuarioPorId: vi.fn(),
}));

vi.mock("../src/db/usuarios", async (importOriginal) => ({
  ...(await importOriginal<typeof import("../src/db/usuarios")>()),
  crearUsuario: bd.crearUsuario,
  buscarUsuarioPorCorreo: bd.buscarUsuarioPorCorreo,
  buscarUsuarioPorId: bd.buscarUsuarioPorId,
}));
// La comparación real, pero espiada para ver contra qué hash se compara
vi.mock("../src/auth/contrasenas", async (importOriginal) => {
  const original = await importOriginal<typeof import("../src/auth/contrasenas")>();
  return { ...original, verificarContrasena: vi.fn(original.verificarContrasena) };
});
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
  bd.buscarUsuarioPorCorreo.mockReset();
  bd.buscarUsuarioPorId.mockReset();
  vi.mocked(verificarContrasena).mockClear();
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

describe("POST /auth/login", () => {
  const credenciales = { correo_usuario: "ana@ejemplo.com", contrasena_usuario: "una-contraseña-segura" };
  const CREDENCIALES_INVALIDAS = {
    error: { codigo: "CREDENCIALES_INVALIDAS", mensaje: "Correo o contraseña incorrectos" },
  };
  // Como lo devuelve buscarUsuarioPorCorreo: con el hash
  let anaConHash: UsuarioConHash;

  beforeAll(async () => {
    anaConHash = { ...ana, contrasenaUsuario: await hashearContrasena(credenciales.contrasena_usuario) };
  });

  it("responde 200 con el token y el usuario, sin el hash que trae la BD", async () => {
    bd.buscarUsuarioPorCorreo.mockResolvedValue(anaConHash);

    const res = await request(app).post("/auth/login").send(credenciales);

    expect(res.status).toBe(200);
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
    expect(res.text).not.toContain("$2");
    expect(leerToken(res.body.token)?.idUsuario).toBe(5);
    expect(almacen.tamano()).toBe(1);
  });

  it("busca el correo en minúsculas y sin espacios", async () => {
    bd.buscarUsuarioPorCorreo.mockResolvedValue(anaConHash);

    const res = await request(app)
      .post("/auth/login")
      .send({ ...credenciales, correo_usuario: "  ANA@Ejemplo.com " });

    expect(res.status).toBe(200);
    expect(bd.buscarUsuarioPorCorreo).toHaveBeenCalledWith("ana@ejemplo.com");
  });

  it("responde 401 CREDENCIALES_INVALIDAS si la contraseña es incorrecta, sin abrir sesión", async () => {
    bd.buscarUsuarioPorCorreo.mockResolvedValue(anaConHash);

    const res = await request(app)
      .post("/auth/login")
      .send({ ...credenciales, contrasena_usuario: "otra-contraseña" });

    expect(res.status).toBe(401);
    expect(res.body).toEqual(CREDENCIALES_INVALIDAS);
    expect(almacen.tamano()).toBe(0);
  });

  it("con un correo que no existe responde igual, y aun así compara contra HASH_FALSO", async () => {
    bd.buscarUsuarioPorCorreo.mockResolvedValue(null);

    const res = await request(app).post("/auth/login").send(credenciales);

    expect(res.status).toBe(401);
    expect(res.body).toEqual(CREDENCIALES_INVALIDAS);
    expect(verificarContrasena).toHaveBeenCalledWith(credenciales.contrasena_usuario, HASH_FALSO);
    expect(almacen.tamano()).toBe(0);
  });

  it("una contraseña de menos de 8 caracteres no da 400: se compara y responde 401", async () => {
    bd.buscarUsuarioPorCorreo.mockResolvedValue(anaConHash);

    const res = await request(app).post("/auth/login").send({ ...credenciales, contrasena_usuario: "corta" });

    expect(res.status).toBe(401);
    expect(res.body).toEqual(CREDENCIALES_INVALIDAS);
  });

  it("responde 400 VALIDACION si falta un campo, sin llegar a la BD", async () => {
    const res = await request(app).post("/auth/login").send({ correo_usuario: "ana@ejemplo.com" });

    expect(res.status).toBe(400);
    expect(res.body.error.codigo).toBe("VALIDACION");
    expect(Object.keys(res.body.error.campos)).toEqual(["contrasena_usuario"]);
    expect(bd.buscarUsuarioPorCorreo).not.toHaveBeenCalled();
  });
});

describe("GET /auth/usuario", () => {
  it("responde 200 con el usuario de la sesión", async () => {
    bd.buscarUsuarioPorId.mockResolvedValue(ana);
    const token = await emitirToken(almacen, ana.idUsuario);

    const res = await request(app).get("/auth/usuario").set("Authorization", `Bearer ${token}`);

    expect(res.status).toBe(200);
    expect(res.body).toEqual({
      usuario: {
        id_usuario: 5,
        nombre_usuario: "Ana López",
        correo_usuario: "ana@ejemplo.com",
        nombre_rol: "usuario",
        creacion_usuario: "2026-11-19T18:30:00.000Z",
      },
    });
    expect(bd.buscarUsuarioPorId).toHaveBeenCalledWith(5);
  });

  it("devuelve el rol que tiene ahora en la BD, no el de cuando inició sesión", async () => {
    const token = await emitirToken(almacen, ana.idUsuario);
    bd.buscarUsuarioPorId.mockResolvedValue({ ...ana, rol: { idRol: 2, nombreRol: "operador" } });

    const res = await request(app).get("/auth/usuario").set("Authorization", `Bearer ${token}`);

    expect(res.body.usuario.nombre_rol).toBe("operador");
  });

  it.each([
    ["sin token", {}],
    ["con un token inválido", { Authorization: "Bearer no-es-un-token" }],
  ])("responde 401 NO_AUTENTICADO %s", async (_caso, encabezados) => {
    const res = await request(app).get("/auth/usuario").set(encabezados);

    expect(res.status).toBe(401);
    expect(res.body.error.codigo).toBe("NO_AUTENTICADO");
  });
});

describe("POST /auth/logout", () => {
  it("responde 204 sin cuerpo y cierra la sesión", async () => {
    const token = await emitirToken(almacen, ana.idUsuario);

    const res = await request(app).post("/auth/logout").set("Authorization", `Bearer ${token}`);

    expect(res.status).toBe(204);
    expect(res.text).toBe("");
    expect(almacen.tamano()).toBe(0);
  });

  it("después del logout, el mismo token ya no sirve aunque no haya vencido", async () => {
    bd.buscarUsuarioPorId.mockResolvedValue(ana);
    const token = await emitirToken(almacen, ana.idUsuario);
    const autorizacion = { Authorization: `Bearer ${token}` };

    expect((await request(app).get("/auth/usuario").set(autorizacion)).status).toBe(200);
    await request(app).post("/auth/logout").set(autorizacion);

    const res = await request(app).get("/auth/usuario").set(autorizacion);
    expect(res.status).toBe(401);
    expect(res.body.error.codigo).toBe("NO_AUTENTICADO");
  });

  it("solo cierra la sesión de ese token: otra sesión del mismo usuario sigue abierta", async () => {
    const celular = await emitirToken(almacen, ana.idUsuario);
    await emitirToken(almacen, ana.idUsuario);

    await request(app).post("/auth/logout").set("Authorization", `Bearer ${celular}`);

    expect(almacen.tamano()).toBe(1);
  });

  it.each([
    ["sin token", {}],
    ["con un token inválido", { Authorization: "Bearer no-es-un-token" }],
  ])("responde 204 %s, sin tocar las sesiones", async (_caso, encabezados) => {
    await emitirToken(almacen, ana.idUsuario);

    const res = await request(app).post("/auth/logout").set(encabezados);

    expect(res.status).toBe(204);
    expect(almacen.tamano()).toBe(1);
  });
});
