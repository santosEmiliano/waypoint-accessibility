// Rutas de las evidencias (#45) con la app real. Sin BD ni Redis; las fotos se escriben en una carpeta temporal
import { existsSync, readdirSync, rmSync, writeFileSync } from "node:fs";
import path from "node:path";
import request from "supertest";
import { afterAll, beforeAll, beforeEach, describe, expect, it, vi } from "vitest";
import { crearAlmacenMemoria } from "../src/auth/sesiones";
import { emitirToken } from "../src/auth/token";
import { Prisma } from "../src/generated/prisma/client";
import type { Reporte } from "../src/db/reportes";
import type { UsuarioPublico } from "../src/db/usuarios";

const carpeta = vi.hoisted(() => {
  const { mkdtempSync } = require("node:fs") as typeof import("node:fs");
  const { tmpdir } = require("node:os") as typeof import("node:os");
  const { join } = require("node:path") as typeof import("node:path");
  const ruta = mkdtempSync(join(tmpdir(), "waypoint-uploads-"));
  process.env.UPLOADS_DIR = ruta;
  process.env.MAX_UPLOAD_MB = "1";
  // Un límite chico para no subir 30 fotos en cada prueba
  process.env.MAX_SUBIDAS_HORA = "3";
  return ruta;
});

// Redis falso para el límite de subidas: contadores que vencen, con un reloj que se puede adelantar
const redis = vi.hoisted(() => {
  let ahora = 0;
  const datos = new Map<string, { valor: number; vence: number }>();
  const vigente = (clave: string) => {
    const dato = datos.get(clave);
    if (dato && dato.vence <= ahora) datos.delete(clave);
    return datos.get(clave);
  };
  return {
    avanzarSegundos: (segundos: number) => (ahora += segundos * 1000),
    limpiar: () => {
      datos.clear();
      ahora = 0;
    },
    cliente: {
      async set(clave: string, valor: string, opciones: { expiration: { value: number }; condition?: string }) {
        if (opciones.condition === "NX" && vigente(clave)) return null;
        datos.set(clave, { valor: Number(valor), vence: ahora + opciones.expiration.value * 1000 });
        return "OK";
      },
      async incr(clave: string) {
        const dato = vigente(clave) ?? { valor: 0, vence: Infinity };
        dato.valor += 1;
        datos.set(clave, dato);
        return dato.valor;
      },
      async ttl(clave: string) {
        const dato = vigente(clave);
        return dato ? Math.ceil((dato.vence - ahora) / 1000) : -2;
      },
    },
  };
});

const bd = vi.hoisted(() => ({
  obtenerReporte: vi.fn(),
  guardarEvidencia: vi.fn(),
  listarEvidencias: vi.fn(),
  contarEvidenciasPorTipo: vi.fn(),
  buscarUsuarioPorId: vi.fn(),
}));

vi.mock("../src/db/reportes", async (importOriginal) => ({
  ...(await importOriginal<typeof import("../src/db/reportes")>()),
  obtenerReporte: bd.obtenerReporte,
}));
vi.mock("../src/db/evidencias", async (importOriginal) => ({
  ...(await importOriginal<typeof import("../src/db/evidencias")>()),
  guardarEvidencia: bd.guardarEvidencia,
  listarEvidencias: bd.listarEvidencias,
  contarEvidenciasPorTipo: bd.contarEvidenciasPorTipo,
}));
vi.mock("../src/db/usuarios", async (importOriginal) => ({
  ...(await importOriginal<typeof import("../src/db/usuarios")>()),
  buscarUsuarioPorId: bd.buscarUsuarioPorId,
}));
vi.mock("../src/redis", () => ({ obtenerRedis: async () => redis.cliente }));
// statfs real, pero espiado para simular un disco casi lleno
const disco = vi.hoisted(() => ({ statfs: undefined as unknown as ReturnType<typeof vi.fn> }));
vi.mock("node:fs/promises", async (importOriginal) => {
  const original = await importOriginal<typeof import("node:fs/promises")>();
  disco.statfs = vi.fn(original.statfs);
  return { ...original, statfs: disco.statfs };
});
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

const operador: UsuarioPublico = {
  idUsuario: 12,
  nombreUsuario: "Luis Pérez",
  correoUsuario: "luis@ejemplo.com",
  creacionUsuario: new Date("2026-11-19T18:30:00Z"),
  rol: { idRol: 2, nombreRol: "operador" },
};

const ESTADOS = [
  { idEstado: 1, nombreEstado: "Reportado", ordenEstado: 1 },
  { idEstado: 2, nombreEstado: "En análisis", ordenEstado: 2 },
  { idEstado: 3, nombreEstado: "En atención", ordenEstado: 3 },
  { idEstado: 4, nombreEstado: "Resuelto", ordenEstado: 4 },
];

const rampa: Reporte = {
  idReporte: 7,
  tituloReporte: "Rampa rota en el edificio 1",
  descripcionReporte: "La rampa de la entrada norte tiene una grieta y una parte hundida.",
  ubicacionReporte: "Edificio 1, entrada norte",
  latitudReporte: new Prisma.Decimal("21.913560"),
  longitudReporte: new Prisma.Decimal("-102.315020"),
  canceladoReporte: false,
  razonCancelacionReporte: null,
  creacionReporte: new Date("2026-11-19T18:30:00Z"),
  actualizacionReporte: new Date("2026-11-19T18:30:00Z"),
  categoria: { idCategoria: 1, nombreCategoria: "Rampas y accesos" },
  estado: ESTADOS[0],
  usuario: { idUsuario: 5, nombreUsuario: "Ana López" },
  operador: null,
};

const luis = { idUsuario: 12, nombreUsuario: "Luis Pérez" };
const enEstado = (orden: number) => ({ ...rampa, operador: luis, estado: ESTADOS[orden - 1] });

// Lo mínimo para que cuente como JPEG: empieza con FF D8 FF
const jpeg = Buffer.from([0xff, 0xd8, 0xff, 0xe0, 0x00, 0x10, 0x4a, 0x46, 0x49, 0x46, 0x00, 0xff, 0xd9]);
const png = Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]);

// Lo que devuelve guardarEvidencia: repite la ruta y el tipo que recibió
function evidenciaGuardada(datos: { idUsuario: number; tipo: string; ruta: string }) {
  return {
    idEvidencia: 31,
    tipoEvidencia: datos.tipo,
    rutaEvidencia: datos.ruta,
    creacionEvidencia: new Date("2026-11-19T18:32:00Z"),
    usuario: datos.idUsuario === 12 ? luis : { idUsuario: 5, nombreUsuario: "Ana López" },
  };
}

const archivos = () => (existsSync(carpeta) ? readdirSync(carpeta) : []);

let tokenAna: Record<string, string>;
let tokenOperador: Record<string, string>;

beforeAll(() => {
  process.env.JWT_SECRET = "secreto-de-pruebas-0123456789";
});

afterAll(() => {
  rmSync(carpeta, { recursive: true, force: true });
});

beforeEach(async () => {
  almacen = crearAlmacenMemoria();
  redis.limpiar();
  for (const funcion of Object.values(bd)) funcion.mockReset();
  for (const archivo of archivos()) rmSync(path.join(carpeta, archivo));
  bd.buscarUsuarioPorId.mockImplementation(async (id: number) => (id === operador.idUsuario ? operador : ana));
  bd.guardarEvidencia.mockImplementation(async (datos) => evidenciaGuardada(datos));
  bd.contarEvidenciasPorTipo.mockResolvedValue({ reporte: 0, atencion: 0 });
  tokenAna = { Authorization: `Bearer ${await emitirToken(almacen, ana.idUsuario)}` };
  tokenOperador = { Authorization: `Bearer ${await emitirToken(almacen, operador.idUsuario)}` };
});

describe("POST /reportes/:id/evidencias", () => {
  it("el creador sube una foto de tipo reporte mientras está en Reportado", async () => {
    bd.obtenerReporte.mockResolvedValue(rampa);

    const res = await request(app).post("/reportes/7/evidencias").set(tokenAna).attach("imagen", jpeg, "foto.jpg");

    expect(res.status).toBe(201);
    expect(res.body.evidencia).toEqual({
      id_evidencia: 31,
      tipo_evidencia: "reporte",
      ruta_evidencia: expect.stringMatching(/^\/uploads\/[0-9a-f-]{36}\.jpg$/),
      creacion_evidencia: "2026-11-19T18:32:00.000Z",
      usuario: { id_usuario: 5, nombre_usuario: "Ana López" },
    });
    // Al usuario solo se le busca entre sus reportes
    expect(bd.obtenerReporte).toHaveBeenCalledWith(7, { idUsuario: 5 });
    // La foto quedó escrita con el nombre que se guardó en la BD, no con el original
    expect(archivos()).toEqual([res.body.evidencia.ruta_evidencia.replace("/uploads/", "")]);
  });

  it.each([2, 3])("el operador asignado sube una foto de tipo atencion en el estado %i", async (orden) => {
    bd.obtenerReporte.mockResolvedValue(enEstado(orden));

    const res = await request(app).post("/reportes/7/evidencias").set(tokenOperador).attach("imagen", jpeg, "obra.jpg");

    expect(res.status).toBe(201);
    expect(res.body.evidencia.tipo_evidencia).toBe("atencion");
    expect(bd.guardarEvidencia).toHaveBeenCalledWith(expect.objectContaining({ idUsuario: 12, tipo: "atencion" }));
  });

  it("responde 415 TIPO_ARCHIVO_INVALIDO si no es JPEG aunque se llame .jpg", async () => {
    const res = await request(app).post("/reportes/7/evidencias").set(tokenAna).attach("imagen", png, "foto.jpg");

    expect(res.status).toBe(415);
    expect(res.body.error.codigo).toBe("TIPO_ARCHIVO_INVALIDO");
    expect(archivos()).toEqual([]);
  });

  it("responde 413 ARCHIVO_DEMASIADO_GRANDE si pasa de MAX_UPLOAD_MB", async () => {
    const grande = Buffer.concat([jpeg, Buffer.alloc(1024 * 1024)]);

    const res = await request(app).post("/reportes/7/evidencias").set(tokenAna).attach("imagen", grande, "foto.jpg");

    expect(res.status).toBe(413);
    expect(res.body.error.codigo).toBe("ARCHIVO_DEMASIADO_GRANDE");
    expect(bd.obtenerReporte).not.toHaveBeenCalled();
  });

  it("responde 400 VALIDACION si no viene el campo imagen", async () => {
    const res = await request(app).post("/reportes/7/evidencias").set(tokenAna).field("titulo", "algo");

    expect(res.status).toBe(400);
    expect(res.body.error.campos).toEqual({ imagen: "Es obligatoria" });
  });

  it("responde 400 VALIDACION si la foto viene en otro campo", async () => {
    const res = await request(app).post("/reportes/7/evidencias").set(tokenAna).attach("foto", jpeg, "foto.jpg");

    expect(res.status).toBe(400);
    expect(res.body.error.codigo).toBe("VALIDACION");
    expect(Object.keys(res.body.error.campos)).toEqual(["imagen"]);
  });

  it("responde 400 VALIDACION si vienen dos fotos", async () => {
    const res = await request(app)
      .post("/reportes/7/evidencias")
      .set(tokenAna)
      .attach("imagen", jpeg, "una.jpg")
      .attach("imagen", jpeg, "dos.jpg");

    expect(res.status).toBe(400);
    expect(archivos()).toEqual([]);
  });

  it("responde 404 NO_ENCONTRADO si el reporte no existe o es de otro usuario", async () => {
    bd.obtenerReporte.mockResolvedValue(null);

    const res = await request(app).post("/reportes/99/evidencias").set(tokenAna).attach("imagen", jpeg, "foto.jpg");

    expect(res.status).toBe(404);
    expect(archivos()).toEqual([]);
  });

  it.each([
    ["ya pasó a En análisis", { ...rampa, estado: ESTADOS[1] }],
    ["está cancelado", { ...rampa, canceladoReporte: true }],
  ])("el creador recibe 422 REPORTE_NO_EDITABLE si %s", async (_caso, reporte) => {
    bd.obtenerReporte.mockResolvedValue(reporte);

    const res = await request(app).post("/reportes/7/evidencias").set(tokenAna).attach("imagen", jpeg, "foto.jpg");

    expect(res.status).toBe(422);
    expect(res.body.error.codigo).toBe("REPORTE_NO_EDITABLE");
    expect(archivos()).toEqual([]);
  });

  it("responde 403 SIN_PERMISO si el operador no es el asignado", async () => {
    bd.obtenerReporte.mockResolvedValue({ ...enEstado(2), operador: { idUsuario: 30, nombreUsuario: "Otra Operadora" } });

    const res = await request(app).post("/reportes/7/evidencias").set(tokenOperador).attach("imagen", jpeg, "obra.jpg");

    expect(res.status).toBe(403);
    expect(res.body.error.codigo).toBe("SIN_PERMISO");
  });

  it.each([
    ["Reportado", enEstado(1)],
    ["Resuelto", enEstado(4)],
    ["cancelado", { ...enEstado(3), canceladoReporte: true }],
  ])("el operador recibe 422 REPORTE_NO_EDITABLE si está %s", async (_caso, reporte) => {
    bd.obtenerReporte.mockResolvedValue(reporte);

    const res = await request(app).post("/reportes/7/evidencias").set(tokenOperador).attach("imagen", jpeg, "obra.jpg");

    expect(res.status).toBe(422);
    expect(res.body.error.codigo).toBe("REPORTE_NO_EDITABLE");
  });

  it("el creador sube la quinta foto del reporte", async () => {
    bd.obtenerReporte.mockResolvedValue(rampa);
    bd.contarEvidenciasPorTipo.mockResolvedValue({ reporte: 4, atencion: 0 });

    const res = await request(app).post("/reportes/7/evidencias").set(tokenAna).attach("imagen", jpeg, "foto.jpg");

    expect(res.status).toBe(201);
    expect(bd.contarEvidenciasPorTipo).toHaveBeenCalledWith(7);
  });

  it("el creador recibe 422 LIMITE_FOTOS con la sexta foto y no se escribe nada", async () => {
    bd.obtenerReporte.mockResolvedValue(rampa);
    bd.contarEvidenciasPorTipo.mockResolvedValue({ reporte: 5, atencion: 0 });

    const res = await request(app).post("/reportes/7/evidencias").set(tokenAna).attach("imagen", jpeg, "foto.jpg");

    expect(res.status).toBe(422);
    expect(res.body.error).toEqual({
      codigo: "LIMITE_FOTOS",
      mensaje: "El reporte ya tiene las 5 fotos del reporte que se permiten",
    });
    expect(bd.guardarEvidencia).not.toHaveBeenCalled();
    expect(archivos()).toEqual([]);
  });

  it("el operador recibe 422 LIMITE_FOTOS con la sexta foto de la atención", async () => {
    bd.obtenerReporte.mockResolvedValue(enEstado(3));
    bd.contarEvidenciasPorTipo.mockResolvedValue({ reporte: 0, atencion: 5 });

    const res = await request(app).post("/reportes/7/evidencias").set(tokenOperador).attach("imagen", jpeg, "obra.jpg");

    expect(res.status).toBe(422);
    expect(res.body.error.mensaje).toBe("El reporte ya tiene las 5 fotos de la atención que se permiten");
    expect(archivos()).toEqual([]);
  });

  it("las fotos del reporte no le quitan lugar a las de la atención", async () => {
    bd.obtenerReporte.mockResolvedValue(enEstado(2));
    bd.contarEvidenciasPorTipo.mockResolvedValue({ reporte: 5, atencion: 0 });

    const res = await request(app).post("/reportes/7/evidencias").set(tokenOperador).attach("imagen", jpeg, "obra.jpg");

    expect(res.status).toBe(201);
    expect(res.body.evidencia.tipo_evidencia).toBe("atencion");
  });

  // MIN_DISCO_LIBRE_MB no se cambia en estas pruebas: 1024 MB. Con bsize 1, bavail son bytes libres
  const MIN_LIBRE = 1024 * 1024 * 1024;

  it("responde 507 SIN_ESPACIO si la foto dejaría el disco con menos del mínimo libre", async () => {
    bd.obtenerReporte.mockResolvedValue(rampa);
    disco.statfs.mockResolvedValueOnce({ bavail: MIN_LIBRE + jpeg.length - 1, bsize: 1 });
    const consola = vi.spyOn(console, "error").mockImplementation(() => {});

    const res = await request(app).post("/reportes/7/evidencias").set(tokenAna).attach("imagen", jpeg, "foto.jpg");

    expect(res.status).toBe(507);
    expect(res.body.error).toEqual({
      codigo: "SIN_ESPACIO",
      mensaje: "El servidor no tiene espacio para más fotos. Intenta más tarde",
    });
    expect(bd.guardarEvidencia).not.toHaveBeenCalled();
    expect(archivos()).toEqual([]);
    // Queda en la consola del servidor para que alguien se entere
    expect(consola).toHaveBeenCalledWith(expect.stringContaining("menos de 1024 MB libres"));
  });

  it("acepta la foto si después de escribirla queda justo el mínimo libre", async () => {
    bd.obtenerReporte.mockResolvedValue(rampa);
    disco.statfs.mockResolvedValueOnce({ bavail: MIN_LIBRE + jpeg.length, bsize: 1 });

    const res = await request(app).post("/reportes/7/evidencias").set(tokenAna).attach("imagen", jpeg, "foto.jpg");

    expect(res.status).toBe(201);
    expect(disco.statfs).toHaveBeenCalledWith(carpeta);
  });

  it("si la BD falla borra la foto que ya había escrito", async () => {
    bd.obtenerReporte.mockResolvedValue(rampa);
    bd.guardarEvidencia.mockRejectedValue(new Error("se cayó la BD"));
    vi.spyOn(console, "error").mockImplementation(() => {});

    const res = await request(app).post("/reportes/7/evidencias").set(tokenAna).attach("imagen", jpeg, "foto.jpg");

    expect(res.status).toBe(500);
    expect(archivos()).toEqual([]);
  });

  it("responde 401 NO_AUTENTICADO sin token", async () => {
    const res = await request(app).post("/reportes/7/evidencias").attach("imagen", jpeg, "foto.jpg");

    expect(res.status).toBe(401);
  });
});

describe("Límite de subidas por usuario (MAX_SUBIDAS_HORA = 3 en estas pruebas)", () => {
  const subirComo = (token: Record<string, string>, archivo = jpeg) =>
    request(app).post("/reportes/7/evidencias").set(token).attach("imagen", archivo, "foto.jpg");

  it("deja 3 subidas y la cuarta responde 429 DEMASIADAS_SUBIDAS con Retry-After", async () => {
    bd.obtenerReporte.mockResolvedValue(rampa);
    for (let i = 0; i < 3; i++) expect((await subirComo(tokenAna)).status).toBe(201);
    bd.obtenerReporte.mockClear();

    const res = await subirComo(tokenAna);

    expect(res.status).toBe(429);
    expect(res.body.error).toEqual({
      codigo: "DEMASIADAS_SUBIDAS",
      mensaje: "Subiste demasiadas fotos. Espera un rato e intenta de nuevo",
    });
    expect(res.headers["retry-after"]).toBe("3600");
    // Se rechaza antes de buscar el reporte y de escribir la foto
    expect(bd.obtenerReporte).not.toHaveBeenCalled();
    expect(archivos()).toHaveLength(3);
  });

  it("los intentos que fallan también cuentan", async () => {
    for (let i = 0; i < 3; i++) expect((await subirComo(tokenAna, png)).status).toBe(415);

    expect((await subirComo(tokenAna)).status).toBe(429);
  });

  it("el límite es de cada usuario: el operador sigue subiendo aunque Ana ya llegó", async () => {
    for (let i = 0; i < 3; i++) await subirComo(tokenAna, png);
    bd.obtenerReporte.mockResolvedValue(enEstado(2));

    expect((await subirComo(tokenOperador)).status).toBe(201);
  });

  it("pasada la hora se puede volver a subir", async () => {
    for (let i = 0; i < 3; i++) await subirComo(tokenAna, png);
    redis.avanzarSegundos(30 * 60);
    expect((await subirComo(tokenAna)).headers["retry-after"]).toBe("1800");

    redis.avanzarSegundos(30 * 60);
    bd.obtenerReporte.mockResolvedValue(rampa);

    expect((await subirComo(tokenAna)).status).toBe(201);
  });
});

describe("GET /reportes/:id/evidencias", () => {
  const fotos = [
    evidenciaGuardada({ idUsuario: 5, tipo: "reporte", ruta: "/uploads/una.jpg" }),
    { ...evidenciaGuardada({ idUsuario: 12, tipo: "atencion", ruta: "/uploads/dos.jpg" }), idEvidencia: 40 },
  ];

  it("responde 200 con las fotos de los dos tipos como las pide el contrato", async () => {
    bd.listarEvidencias.mockResolvedValue(fotos);

    const res = await request(app).get("/reportes/7/evidencias").set(tokenAna);

    expect(res.status).toBe(200);
    expect(res.body.evidencias).toEqual([
      {
        id_evidencia: 31,
        tipo_evidencia: "reporte",
        ruta_evidencia: "/uploads/una.jpg",
        creacion_evidencia: "2026-11-19T18:32:00.000Z",
        usuario: { id_usuario: 5, nombre_usuario: "Ana López" },
      },
      {
        id_evidencia: 40,
        tipo_evidencia: "atencion",
        ruta_evidencia: "/uploads/dos.jpg",
        creacion_evidencia: "2026-11-19T18:32:00.000Z",
        usuario: { id_usuario: 12, nombre_usuario: "Luis Pérez" },
      },
    ]);
  });

  it("al usuario solo lo busca entre sus reportes y al operador entre todos", async () => {
    bd.listarEvidencias.mockResolvedValue([]);

    await request(app).get("/reportes/7/evidencias").set(tokenAna);
    await request(app).get("/reportes/7/evidencias").set(tokenOperador);

    expect(bd.listarEvidencias).toHaveBeenNthCalledWith(1, 7, { idUsuario: 5 });
    expect(bd.listarEvidencias).toHaveBeenNthCalledWith(2, 7, { idUsuario: undefined });
  });

  it("responde 200 con la lista vacía si el reporte no tiene fotos", async () => {
    bd.listarEvidencias.mockResolvedValue([]);

    const res = await request(app).get("/reportes/7/evidencias").set(tokenOperador);

    expect(res.status).toBe(200);
    expect(res.body).toEqual({ evidencias: [] });
  });

  it("responde 404 NO_ENCONTRADO si el reporte no existe o es de otro usuario", async () => {
    bd.listarEvidencias.mockResolvedValue(null);

    const res = await request(app).get("/reportes/99/evidencias").set(tokenAna);

    expect(res.status).toBe(404);
    expect(res.body.error.codigo).toBe("NO_ENCONTRADO");
  });

  it("responde 400 VALIDACION si el id no es un número", async () => {
    const res = await request(app).get("/reportes/abc/evidencias").set(tokenAna);

    expect(res.status).toBe(400);
    expect(bd.listarEvidencias).not.toHaveBeenCalled();
  });

  it("responde 401 NO_AUTENTICADO sin token", async () => {
    const res = await request(app).get("/reportes/7/evidencias");

    expect(res.status).toBe(401);
  });
});

describe("GET /uploads/<archivo>", () => {
  const nombre = "3f2b8c1e-9a4d-4e7b-b1c2-5d6e7f8a9b0c.jpg";

  it("devuelve la imagen tal cual como image/jpeg, sin token", async () => {
    writeFileSync(path.join(carpeta, nombre), jpeg);

    const res = await request(app).get(`/uploads/${nombre}`);

    expect(res.status).toBe(200);
    expect(res.headers["content-type"]).toBe("image/jpeg");
    // El navegador la trata como imagen aunque traiga otra cosa adentro
    expect(res.headers["x-content-type-options"]).toBe("nosniff");
    expect(Buffer.from(res.body)).toEqual(jpeg);
  });

  it("responde 404 NO_ENCONTRADO si la imagen no existe", async () => {
    const res = await request(app).get(`/uploads/${nombre}`);

    expect(res.status).toBe(404);
    expect(res.body.error.codigo).toBe("NO_ENCONTRADO");
  });

  it("no deja salir de la carpeta con ../", async () => {
    const res = await request(app).get("/uploads/..%2f..%2fpackage.json");

    expect(res.status).toBe(404);
    expect(res.body.error.codigo).toBe("NO_ENCONTRADO");
  });

  it("no lista la carpeta", async () => {
    writeFileSync(path.join(carpeta, nombre), jpeg);

    const res = await request(app).get("/uploads/");

    expect(res.status).toBe(404);
  });
});
