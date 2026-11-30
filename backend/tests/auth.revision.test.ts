// Revisión de autenticación, roles, tokens y contraseñas: casos borde que no cubre tests/auth.test.ts.
// Usa sesiones en memoria y usuarios falsos: no necesita Redis ni la BD.
import express, { type NextFunction, type Request, type Response } from "express";
import jwt from "jsonwebtoken";
import request from "supertest";
import { afterEach, beforeEach, describe, expect, it, vi, type Mock } from "vitest";
import { HASH_FALSO, RONDAS_BCRYPT, hashearContrasena, validarContrasena, verificarContrasena } from "../src/auth/contrasenas";
import { crearAutenticar, extraerToken, requerirRol, soloOperador } from "../src/auth/middleware";
import { crearAlmacenMemoria, type AlmacenSesiones } from "../src/auth/sesiones";
import { cerrarSesion, emitirToken, leerToken } from "../src/auth/token";
import type { UsuarioPublico } from "../src/db/usuarios";

const SECRETO = "secreto-de-pruebas-0123456789";

const usuarioNormal: UsuarioPublico = {
  idUsuario: 1,
  nombreUsuario: "Ana",
  correoUsuario: "ana@correo.com",
  creacionUsuario: new Date("2026-11-20T00:00:00Z"),
  rol: { idRol: 1, nombreRol: "usuario" },
};
const operador: UsuarioPublico = { ...usuarioNormal, idUsuario: 2, nombreUsuario: "Op", rol: { idRol: 2, nombreRol: "operador" } };

const firmar = (carga: object, opciones: jwt.SignOptions = {}) =>
  jwt.sign(carga, SECRETO, { algorithm: "HS256", expiresIn: "1h", ...opciones });

// El mismo manejador de errores que src/app.ts (sin el log)
const manejadorErrores = (_error: Error, _req: Request, res: Response, _next: NextFunction) => {
  res.status(500).json({ error: { codigo: "ERROR_INTERNO", mensaje: "Ocurrió un error en el servidor" } });
};

beforeEach(() => {
  process.env.JWT_SECRET = SECRETO;
  process.env.JWT_EXPIRES_IN = "8h";
});

afterEach(() => {
  vi.restoreAllMocks();
});

describe("requerirRol", () => {
  // App donde el usuario de la petición lo pone la prueba, sin token
  function appConUsuario(usuario: UsuarioPublico | undefined, ...middlewares: express.RequestHandler[]) {
    const app = express();
    app.use((req, _res, next) => {
      req.usuario = usuario;
      next();
    });
    app.get("/ruta", ...middlewares, (_req, res) => {
      res.json({ ok: true });
    });
    return app;
  }

  it("con varios roles deja pasar a cualquiera de ellos", async () => {
    const regla = requerirRol("operador", "usuario");
    expect((await request(appConUsuario(usuarioNormal, regla)).get("/ruta")).status).toBe(200);
    expect((await request(appConUsuario(operador, regla)).get("/ruta")).status).toBe(200);
  });

  it("sin roles no deja pasar a nadie", async () => {
    const res = await request(appConUsuario(operador, requerirRol())).get("/ruta");
    expect(res.status).toBe(403);
    expect(res.body.error.codigo).toBe("SIN_PERMISO");
  });

  it.each(["Operador", "OPERADOR", " operador", "operador "])("el nombre del rol se compara exacto: %j no es operador", async (nombreRol) => {
    const parecido = { ...operador, rol: { idRol: 9, nombreRol } };
    expect((await request(appConUsuario(parecido, soloOperador)).get("/ruta")).status).toBe(403);
  });

  it("soloOperador deja pasar al operador, rechaza al usuario y sin usuario responde 401", async () => {
    expect((await request(appConUsuario(operador, soloOperador)).get("/ruta")).status).toBe(200);
    expect((await request(appConUsuario(usuarioNormal, soloOperador)).get("/ruta")).status).toBe(403);
    expect((await request(appConUsuario(undefined, soloOperador)).get("/ruta")).status).toBe(401);
  });
});

describe("autenticar: orden y fallas", () => {
  let almacen: AlmacenSesiones;
  let buscarUsuario: Mock<(id: number) => Promise<UsuarioPublico | null>>;

  function crearApp(obtenerAlmacen: () => Promise<AlmacenSesiones> = async () => almacen) {
    const autenticar = crearAutenticar({ almacen: obtenerAlmacen, buscarUsuario: (id) => buscarUsuario(id) });
    const app = express();
    app.get("/protegida", autenticar, (req, res) => {
      res.json({ usuario: req.usuario });
    });
    app.use(manejadorErrores);
    return app;
  }

  beforeEach(() => {
    almacen = crearAlmacenMemoria();
    buscarUsuario = vi.fn(async (id: number) => (id === 1 ? usuarioNormal : null));
  });

  it("si la sesion no existe responde 401 sin ir a la BD", async () => {
    const token = firmar({}, { subject: "1", jwtid: "sin-sesion" });
    const res = await request(crearApp()).get("/protegida").set("Authorization", `Bearer ${token}`);
    expect(res.status).toBe(401);
    expect(buscarUsuario).not.toHaveBeenCalled();
  });

  it("si consultar la sesion falla responde 500 (no 401) y no va a la BD", async () => {
    const token = await emitirToken(almacen, 1);
    almacen.existe = async () => {
      throw new Error("READONLY You can't write against a read only replica");
    };
    const res = await request(crearApp()).get("/protegida").set("Authorization", `Bearer ${token}`);
    expect(res.status).toBe(500);
    expect(res.body.error.codigo).toBe("ERROR_INTERNO");
    expect(buscarUsuario).not.toHaveBeenCalled();
  });

  it("si falta JWT_SECRET en el servidor responde 500, no 401: es un error de configuracion", async () => {
    const token = await emitirToken(almacen, 1);
    delete process.env.JWT_SECRET;
    const res = await request(crearApp()).get("/protegida").set("Authorization", `Bearer ${token}`);
    expect(res.status).toBe(500);
    expect(res.body.error.codigo).toBe("ERROR_INTERNO");
  });
});

describe("extraerToken: encabezados raros", () => {
  const conEncabezado = (authorization: string) => ({ headers: { authorization } }) as never;

  it.each(["Bearer  abc", " Bearer abc", "Bearer\tabc", "Bearerabc"])("rechaza %j", (encabezado) => {
    expect(extraerToken(conEncabezado(encabezado))).toBeNull();
  });

  it("acepta BEARER en mayusculas", () => {
    expect(extraerToken(conEncabezado("BEARER abc"))).toBe("abc");
  });
});

describe("leerToken: cargas invalidas aunque esten bien firmadas", () => {
  it.each([
    ["sub 0", { sub: "0", jti: "x" }],
    ["sub negativo", { sub: "-1", jti: "x" }],
    ["sub con letras", { sub: "abc", jti: "x" }],
    ["sub con decimales", { sub: "1.5", jti: "x" }],
    ["sin sub", { jti: "x" }],
    ["sin jti", { sub: "1" }],
  ])("devuelve null con %s", (_caso, carga) => {
    expect(leerToken(firmar(carga))).toBeNull();
  });

  it("rechaza un token firmado con el mismo secreto pero con HS512: solo se acepta HS256", () => {
    const token = jwt.sign({}, SECRETO, { algorithm: "HS512", subject: "1", jwtid: "x", expiresIn: "1h" });
    expect(leerToken(token)).toBeNull();
  });

  it("rechaza un token que todavia no es valido (nbf en el futuro)", () => {
    expect(leerToken(firmar({}, { subject: "1", jwtid: "x", notBefore: "1h" }))).toBeNull();
  });
});

describe("emitirToken y la vigencia de la sesion", () => {
  // Almacén que solo anota lo que le piden guardar
  function almacenEspia() {
    const guardadas: { idSesion: string; idUsuario: number; segundos: number }[] = [];
    const almacen: AlmacenSesiones = {
      async guardar(idSesion, idUsuario, segundos) {
        guardadas.push({ idSesion, idUsuario, segundos });
      },
      existe: async () => true,
      borrar: async () => {},
      cerrarDeUsuario: async () => {},
    };
    return { almacen, guardadas };
  }

  it("la sesion se guarda con el mismo id (jti), el mismo usuario y la misma vigencia que el token", async () => {
    const { almacen, guardadas } = almacenEspia();
    const token = await emitirToken(almacen, 7);
    const { jti, sub, exp, iat } = jwt.decode(token) as jwt.JwtPayload;
    expect(guardadas).toEqual([{ idSesion: jti, idUsuario: 7, segundos: exp! - iat! }]);
    expect(sub).toBe("7");
  });

  it("con un JWT_EXPIRES_IN invalido falla y no deja una sesion guardada", async () => {
    process.env.JWT_EXPIRES_IN = "para siempre";
    const almacen = crearAlmacenMemoria();
    await expect(emitirToken(almacen, 1)).rejects.toThrow(/expiresIn/);
    expect(almacen.tamano()).toBe(0);
  });
});

describe("cerrarSesion y el almacen en memoria", () => {
  it("con un token vencido o basura no falla ni borra nada (la sesion vence sola)", async () => {
    const almacen = crearAlmacenMemoria();
    await almacen.guardar("x", 1, 3600);
    const vencido = firmar({}, { subject: "1", jwtid: "x", expiresIn: -10 });
    await expect(cerrarSesion(almacen, vencido)).resolves.toBeUndefined();
    await expect(cerrarSesion(almacen, "basura")).resolves.toBeUndefined();
    expect(await almacen.existe("x", 1)).toBe(true);
  });

  it("una sesion en memoria vale hasta justo antes de su hora de vencimiento", async () => {
    let ahora = 1_000_000;
    const almacen = crearAlmacenMemoria(() => ahora);
    await almacen.guardar("x", 1, 10);
    ahora += 9_999;
    expect(await almacen.existe("x", 1)).toBe(true);
    ahora += 1;
    expect(await almacen.existe("x", 1)).toBe(false);
    expect(almacen.tamano()).toBe(0);
  });
});

describe("contrasenas: casos borde", () => {
  it("verificar contra algo que no es un hash de bcrypt devuelve false, no lanza", async () => {
    expect(await verificarContrasena("Contrasena123", "x")).toBe(false);
    expect(await verificarContrasena("Contrasena123", "")).toBe(false);
  });

  it("HASH_FALSO usa el mismo costo que los hashes reales, para que el login tarde lo mismo", async () => {
    expect(HASH_FALSO.split("$")[2]).toBe(String(RONDAS_BCRYPT));
    expect((await hashearContrasena("Contrasena123")).split("$")[2]).toBe(String(RONDAS_BCRYPT));
    expect(await verificarContrasena("contrasena-que-alguien-escribe", HASH_FALSO)).toBe(false);
  });

  it("bcrypt ignora lo que pasa de 72 bytes: por eso validarContrasena pone ese tope", async () => {
    const base = "a".repeat(72);
    const hash = await hashearContrasena(`${base}X`);
    expect(await verificarContrasena(`${base}Y`, hash)).toBe(true);
    expect(validarContrasena(`${base}X`)).not.toBeNull();
  });
});
