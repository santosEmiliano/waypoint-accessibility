// Rutas de los reportes (#30) con la app real. Sin BD ni Redis: se simulan las funciones de la BD y las sesiones
import request from "supertest";
import { beforeAll, beforeEach, describe, expect, it, vi } from "vitest";
import { crearAlmacenMemoria } from "../src/auth/sesiones";
import { emitirToken } from "../src/auth/token";
import { Prisma } from "../src/generated/prisma/client";
import type { Reporte } from "../src/db/reportes";
import type { UsuarioPublico } from "../src/db/usuarios";

const bd = vi.hoisted(() => ({
  crearReporte: vi.fn(),
  listarReportes: vi.fn(),
  contarReportesPorEstado: vi.fn(),
  obtenerReporte: vi.fn(),
  editarReporte: vi.fn(),
  cancelarReporte: vi.fn(),
  asignarReporte: vi.fn(),
  cambiarEstadoReporte: vi.fn(),
  registrarAccionCorrectiva: vi.fn(),
  listarEstados: vi.fn(),
  contarEvidenciasPorTipo: vi.fn(),
  consultarHistorial: vi.fn(),
  buscarUsuarioPorId: vi.fn(),
}));

vi.mock("../src/db/reportes", async (importOriginal) => ({
  ...(await importOriginal<typeof import("../src/db/reportes")>()),
  crearReporte: bd.crearReporte,
  listarReportes: bd.listarReportes,
  contarReportesPorEstado: bd.contarReportesPorEstado,
  obtenerReporte: bd.obtenerReporte,
  editarReporte: bd.editarReporte,
  cancelarReporte: bd.cancelarReporte,
  asignarReporte: bd.asignarReporte,
  cambiarEstadoReporte: bd.cambiarEstadoReporte,
  registrarAccionCorrectiva: bd.registrarAccionCorrectiva,
}));
vi.mock("../src/db/categorias", async (importOriginal) => ({
  ...(await importOriginal<typeof import("../src/db/categorias")>()),
  listarEstados: bd.listarEstados,
}));
vi.mock("../src/db/evidencias", async (importOriginal) => ({
  ...(await importOriginal<typeof import("../src/db/evidencias")>()),
  contarEvidenciasPorTipo: bd.contarEvidenciasPorTipo,
}));
vi.mock("../src/db/historial", async (importOriginal) => ({
  ...(await importOriginal<typeof import("../src/db/historial")>()),
  consultarHistorial: bd.consultarHistorial,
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

const operador: UsuarioPublico = {
  idUsuario: 12,
  nombreUsuario: "Luis Pérez",
  correoUsuario: "luis@ejemplo.com",
  creacionUsuario: new Date("2026-11-19T18:30:00Z"),
  rol: { idRol: 2, nombreRol: "operador" },
};

// Como lo devuelve la BD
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
  estado: { idEstado: 1, nombreEstado: "Reportado", ordenEstado: 1 },
  usuario: { idUsuario: 5, nombreUsuario: "Ana López" },
  operador: null,
};

// Como lo pide el contrato (docs/api.md, "Cómo se ve un reporte")
const rampaRespuesta = {
  id_reporte: 7,
  titulo_reporte: "Rampa rota en el edificio 1",
  descripcion_reporte: "La rampa de la entrada norte tiene una grieta y una parte hundida.",
  ubicacion_reporte: "Edificio 1, entrada norte",
  latitud_reporte: 21.91356,
  longitud_reporte: -102.31502,
  cancelado_reporte: false,
  razon_cancelacion_reporte: null,
  creacion_reporte: "2026-11-19T18:30:00.000Z",
  actualizacion_reporte: "2026-11-19T18:30:00.000Z",
  categoria: { id_categoria: 1, nombre_categoria: "Rampas y accesos" },
  estado: { id_estado: 1, nombre_estado: "Reportado", orden_estado: 1 },
  usuario: { id_usuario: 5, nombre_usuario: "Ana López" },
  operador: null,
};

const cuerpoRampa = {
  titulo_reporte: "Rampa rota en el edificio 1",
  descripcion_reporte: "La rampa de la entrada norte tiene una grieta y una parte hundida.",
  id_categoria: 1,
  ubicacion_reporte: "Edificio 1, entrada norte",
  latitud_reporte: 21.91356,
  longitud_reporte: -102.31502,
};

let tokenAna: Record<string, string>;
let tokenOperador: Record<string, string>;

beforeAll(() => {
  process.env.JWT_SECRET = "secreto-de-pruebas-0123456789";
});

beforeEach(async () => {
  almacen = crearAlmacenMemoria();
  for (const funcion of Object.values(bd)) funcion.mockReset();
  bd.buscarUsuarioPorId.mockImplementation(async (id: number) => (id === operador.idUsuario ? operador : ana));
  tokenAna = { Authorization: `Bearer ${await emitirToken(almacen, ana.idUsuario)}` };
  tokenOperador = { Authorization: `Bearer ${await emitirToken(almacen, operador.idUsuario)}` };
});

describe("POST /reportes", () => {
  it("responde 201 con el reporte como lo pide el contrato", async () => {
    bd.crearReporte.mockResolvedValue(rampa);

    const res = await request(app).post("/reportes").set(tokenAna).send(cuerpoRampa);

    expect(res.status).toBe(201);
    expect(res.body).toEqual({ reporte: rampaRespuesta });
    expect(bd.crearReporte).toHaveBeenCalledWith({
      idUsuario: 5,
      titulo: "Rampa rota en el edificio 1",
      descripcion: "La rampa de la entrada norte tiene una grieta y una parte hundida.",
      idCategoria: 1,
      ubicacion: "Edificio 1, entrada norte",
      latitud: 21.91356,
      longitud: -102.31502,
    });
  });

  it("sin coordenadas las manda en null", async () => {
    bd.crearReporte.mockResolvedValue({ ...rampa, latitudReporte: null, longitudReporte: null });
    const { latitud_reporte, longitud_reporte, ...sinCoordenadas } = cuerpoRampa;

    const res = await request(app).post("/reportes").set(tokenAna).send(sinCoordenadas);

    expect(res.status).toBe(201);
    expect(res.body.reporte.latitud_reporte).toBeNull();
    expect(bd.crearReporte).toHaveBeenCalledWith(expect.objectContaining({ latitud: null, longitud: null }));
  });

  it("responde 400 VALIDACION con los campos que faltan, sin llegar a la BD", async () => {
    const res = await request(app).post("/reportes").set(tokenAna).send({ titulo_reporte: "Rampa" });

    expect(res.status).toBe(400);
    expect(res.body.error.codigo).toBe("VALIDACION");
    expect(Object.keys(res.body.error.campos)).toEqual(
      expect.arrayContaining(["descripcion_reporte", "id_categoria", "ubicacion_reporte"]),
    );
    expect(bd.crearReporte).not.toHaveBeenCalled();
  });

  it("responde 400 VALIDACION en id_categoria si la categoría no existe (llave foránea)", async () => {
    bd.crearReporte.mockRejectedValue(Object.assign(new Error("llave foránea"), { code: "P2003" }));

    const res = await request(app).post("/reportes").set(tokenAna).send({ ...cuerpoRampa, id_categoria: 99 });

    expect(res.status).toBe(400);
    expect(res.body).toEqual({
      error: { codigo: "VALIDACION", mensaje: "Hay campos inválidos", campos: { id_categoria: "No existe" } },
    });
  });

  it("responde 403 SIN_PERMISO si lo intenta un operador", async () => {
    const res = await request(app).post("/reportes").set(tokenOperador).send(cuerpoRampa);

    expect(res.status).toBe(403);
    expect(res.body.error.codigo).toBe("SIN_PERMISO");
    expect(bd.crearReporte).not.toHaveBeenCalled();
  });

  it("responde 401 NO_AUTENTICADO sin token", async () => {
    const res = await request(app).post("/reportes").send(cuerpoRampa);

    expect(res.status).toBe(401);
    expect(res.body.error.codigo).toBe("NO_AUTENTICADO");
  });
});

describe("GET /reportes", () => {
  beforeEach(() => {
    bd.listarReportes.mockResolvedValue([rampa]);
  });

  it("responde 200 con los reportes como los pide el contrato", async () => {
    const res = await request(app).get("/reportes").set(tokenAna);

    expect(res.status).toBe(200);
    expect(res.body).toEqual({ reportes: [rampaRespuesta] });
  });

  it("al usuario solo le busca los suyos", async () => {
    await request(app).get("/reportes").set(tokenAna);

    expect(bd.listarReportes).toHaveBeenCalledWith(expect.objectContaining({ idUsuario: 5 }), expect.anything());
  });

  it("al operador le busca los de todos", async () => {
    await request(app).get("/reportes").set(tokenOperador);

    expect(bd.listarReportes.mock.calls[0]?.[0].idUsuario).toBeUndefined();
  });

  it("pasa los filtros y la página ya convertidos (lo que pidió Santos)", async () => {
    await request(app)
      .get("/reportes?id_estado=2&id_categoria=1&q=rampa&cancelados=true&limite=10&desde=20&orden=actualizacion")
      .set(tokenOperador);

    expect(bd.listarReportes).toHaveBeenCalledWith(
      { idUsuario: undefined, idEstado: 2, idCategoria: 1, texto: "rampa", cancelados: true },
      { limite: 10, desde: 20, orden: "actualizacion" },
    );
  });

  it("sin filtros ni página no manda ninguno (trae todos, del más nuevo al más viejo)", async () => {
    await request(app).get("/reportes").set(tokenOperador);

    expect(bd.listarReportes).toHaveBeenCalledWith(
      { idUsuario: undefined, idEstado: undefined, idCategoria: undefined, texto: undefined, cancelados: undefined },
      { limite: undefined, desde: undefined, orden: undefined },
    );
  });

  it.each([
    ["limite", "limite=101"],
    ["limite", "limite=0"],
    ["desde", "desde=-1"],
    ["orden", "orden=CREACION"],
    ["id_estado", "id_estado=abc"],
  ])("responde 400 VALIDACION en %s con ?%s, sin llegar a la BD", async (campo, query) => {
    const res = await request(app).get(`/reportes?${query}`).set(tokenAna);

    expect(res.status).toBe(400);
    expect(res.body.error.codigo).toBe("VALIDACION");
    expect(Object.keys(res.body.error.campos)).toEqual([campo]);
    expect(bd.listarReportes).not.toHaveBeenCalled();
  });

  it("responde 401 NO_AUTENTICADO sin token", async () => {
    const res = await request(app).get("/reportes");

    expect(res.status).toBe(401);
    expect(bd.listarReportes).not.toHaveBeenCalled();
  });
});

describe("GET /reportes/resumen", () => {
  beforeEach(() => {
    bd.contarReportesPorEstado.mockResolvedValue([
      { idEstado: 1, total: 2 },
      { idEstado: 2, total: 0 },
      { idEstado: 3, total: 1 },
      { idEstado: 4, total: 0 },
    ]);
  });

  it("responde 200 con un arreglo suelto de los 4 estados, como lo pidió Santos", async () => {
    const res = await request(app).get("/reportes/resumen").set(tokenAna);

    expect(res.status).toBe(200);
    expect(res.body).toEqual([
      { id_estado: 1, total: 2 },
      { id_estado: 2, total: 0 },
      { id_estado: 3, total: 1 },
      { id_estado: 4, total: 0 },
    ]);
  });

  it("al usuario solo le cuenta los suyos y al operador los de todos", async () => {
    await request(app).get("/reportes/resumen").set(tokenAna);
    await request(app).get("/reportes/resumen").set(tokenOperador);

    expect(bd.contarReportesPorEstado.mock.calls[0]?.[0].idUsuario).toBe(5);
    expect(bd.contarReportesPorEstado.mock.calls[1]?.[0].idUsuario).toBeUndefined();
  });

  it("pasa la categoría y el texto", async () => {
    await request(app).get("/reportes/resumen?id_categoria=1&q=rampa").set(tokenOperador);

    expect(bd.contarReportesPorEstado).toHaveBeenCalledWith({ idUsuario: undefined, idCategoria: 1, texto: "rampa" });
  });

  it("ignora los filtros que no son del resumen (estado, cancelados y página)", async () => {
    const res = await request(app)
      .get("/reportes/resumen?id_estado=2&cancelados=true&limite=5")
      .set(tokenOperador);

    expect(res.status).toBe(200);
    expect(bd.contarReportesPorEstado).toHaveBeenCalledWith({
      idUsuario: undefined,
      idCategoria: undefined,
      texto: undefined,
    });
  });

  it("responde 400 VALIDACION si la categoría no es un número", async () => {
    const res = await request(app).get("/reportes/resumen?id_categoria=abc").set(tokenAna);

    expect(res.status).toBe(400);
    expect(Object.keys(res.body.error.campos)).toEqual(["id_categoria"]);
    expect(bd.contarReportesPorEstado).not.toHaveBeenCalled();
  });

  it("responde 401 NO_AUTENTICADO sin token", async () => {
    const res = await request(app).get("/reportes/resumen");

    expect(res.status).toBe(401);
    expect(bd.contarReportesPorEstado).not.toHaveBeenCalled();
  });
});

describe("GET /reportes/:id/historial", () => {
  const reportado = { idEstado: 1, nombreEstado: "Reportado", ordenEstado: 1 };
  const enAnalisis = { idEstado: 2, nombreEstado: "En análisis", ordenEstado: 2 };
  const filas = [
    {
      idHistorial: 101,
      tipoHistorial: "creacion",
      descripcionHistorial: null,
      creacionHistorial: new Date("2026-11-19T18:30:00Z"),
      estadoAnterior: null,
      estadoNuevo: reportado,
      usuario: { idUsuario: 5, nombreUsuario: "Ana López" },
    },
    {
      idHistorial: 108,
      tipoHistorial: "cambio_estado",
      descripcionHistorial: "Se revisó en sitio",
      creacionHistorial: new Date("2026-11-20T09:15:00Z"),
      estadoAnterior: reportado,
      estadoNuevo: enAnalisis,
      usuario: { idUsuario: 12, nombreUsuario: "Luis Pérez" },
    },
  ];

  it("responde 200 con la línea de tiempo como la pide el contrato", async () => {
    bd.consultarHistorial.mockResolvedValue(filas);

    const res = await request(app).get("/reportes/7/historial").set(tokenAna);

    expect(res.status).toBe(200);
    expect(res.body.historial).toEqual([
      {
        id_historial: 101,
        tipo_historial: "creacion",
        estado_anterior: null,
        estado_nuevo: { id_estado: 1, nombre_estado: "Reportado", orden_estado: 1 },
        descripcion_historial: null,
        creacion_historial: "2026-11-19T18:30:00.000Z",
        usuario: { id_usuario: 5, nombre_usuario: "Ana López" },
      },
      {
        id_historial: 108,
        tipo_historial: "cambio_estado",
        estado_anterior: { id_estado: 1, nombre_estado: "Reportado", orden_estado: 1 },
        estado_nuevo: { id_estado: 2, nombre_estado: "En análisis", orden_estado: 2 },
        descripcion_historial: "Se revisó en sitio",
        creacion_historial: "2026-11-20T09:15:00.000Z",
        usuario: { id_usuario: 12, nombre_usuario: "Luis Pérez" },
      },
    ]);
  });

  it("al usuario solo lo busca entre sus reportes y al operador entre todos", async () => {
    bd.consultarHistorial.mockResolvedValue(filas);

    await request(app).get("/reportes/7/historial").set(tokenAna);
    await request(app).get("/reportes/7/historial").set(tokenOperador);

    expect(bd.consultarHistorial).toHaveBeenNthCalledWith(1, 7, { idUsuario: 5 });
    expect(bd.consultarHistorial).toHaveBeenNthCalledWith(2, 7, { idUsuario: undefined });
  });

  it("responde 404 NO_ENCONTRADO si el reporte no existe o es de otro usuario", async () => {
    bd.consultarHistorial.mockResolvedValue(null);

    const res = await request(app).get("/reportes/99/historial").set(tokenAna);

    expect(res.status).toBe(404);
    expect(res.body.error.codigo).toBe("NO_ENCONTRADO");
  });

  it("responde 400 VALIDACION si el id no es un número", async () => {
    const res = await request(app).get("/reportes/abc/historial").set(tokenAna);

    expect(res.status).toBe(400);
    expect(bd.consultarHistorial).not.toHaveBeenCalled();
  });

  it("responde 401 NO_AUTENTICADO sin token", async () => {
    const res = await request(app).get("/reportes/7/historial");

    expect(res.status).toBe(401);
  });
});

describe("GET /reportes/:id", () => {
  it("responde 200 con el reporte como lo pide el contrato", async () => {
    bd.obtenerReporte.mockResolvedValue(rampa);

    const res = await request(app).get("/reportes/7").set(tokenAna);

    expect(res.status).toBe(200);
    expect(res.body).toEqual({ reporte: rampaRespuesta });
  });

  it("al usuario solo le busca entre los suyos", async () => {
    bd.obtenerReporte.mockResolvedValue(rampa);

    await request(app).get("/reportes/7").set(tokenAna);

    expect(bd.obtenerReporte).toHaveBeenCalledWith(7, { idUsuario: 5 });
  });

  it("al operador le busca entre todos", async () => {
    bd.obtenerReporte.mockResolvedValue(rampa);

    await request(app).get("/reportes/7").set(tokenOperador);

    expect(bd.obtenerReporte).toHaveBeenCalledWith(7, { idUsuario: undefined });
  });

  it("responde 404 NO_ENCONTRADO si no existe o es de otro usuario", async () => {
    bd.obtenerReporte.mockResolvedValue(null);

    const res = await request(app).get("/reportes/99").set(tokenAna);

    expect(res.status).toBe(404);
    expect(res.body).toEqual({ error: { codigo: "NO_ENCONTRADO", mensaje: "El reporte no existe" } });
  });

  it("responde 400 VALIDACION si el id no es un número, sin llegar a la BD", async () => {
    const res = await request(app).get("/reportes/abc").set(tokenAna);

    expect(res.status).toBe(400);
    expect(Object.keys(res.body.error.campos)).toEqual(["id"]);
    expect(bd.obtenerReporte).not.toHaveBeenCalled();
  });

  it.each(["/reportes/%", "/reportes/%zz"])("%s (URL mal escrita) responde 400 VALIDACION, no 500", async (ruta) => {
    const res = await request(app).get(ruta).set(tokenAna);

    expect(res.status).toBe(400);
    expect(res.body).toEqual({ error: { codigo: "VALIDACION", mensaje: "La URL no es válida", campos: {} } });
  });

  it("/reportes/resumen no se toma como id", async () => {
    bd.contarReportesPorEstado.mockResolvedValue([]);

    await request(app).get("/reportes/resumen").set(tokenAna);

    expect(bd.contarReportesPorEstado).toHaveBeenCalled();
    expect(bd.obtenerReporte).not.toHaveBeenCalled();
  });

  it("responde 401 NO_AUTENTICADO sin token", async () => {
    const res = await request(app).get("/reportes/7");

    expect(res.status).toBe(401);
    expect(bd.obtenerReporte).not.toHaveBeenCalled();
  });
});

describe("PUT /reportes/:id", () => {
  it("responde 200 con el reporte editado", async () => {
    bd.editarReporte.mockResolvedValue({ resultado: "ok", reporte: { ...rampa, tituloReporte: "Rampa rota y resbalosa" } });

    const res = await request(app)
      .put("/reportes/7")
      .set(tokenAna)
      .send({ ...cuerpoRampa, titulo_reporte: "Rampa rota y resbalosa" });

    expect(res.status).toBe(200);
    expect(res.body.reporte.titulo_reporte).toBe("Rampa rota y resbalosa");
    expect(bd.editarReporte).toHaveBeenCalledWith({
      idReporte: 7,
      idUsuario: 5,
      titulo: "Rampa rota y resbalosa",
      descripcion: "La rampa de la entrada norte tiene una grieta y una parte hundida.",
      idCategoria: 1,
      ubicacion: "Edificio 1, entrada norte",
      latitud: 21.91356,
      longitud: -102.31502,
    });
  });

  it("sin coordenadas las manda en null (se reemplaza el reporte completo)", async () => {
    bd.editarReporte.mockResolvedValue({ resultado: "ok", reporte: rampa });
    const { latitud_reporte, longitud_reporte, ...sinCoordenadas } = cuerpoRampa;

    await request(app).put("/reportes/7").set(tokenAna).send(sinCoordenadas);

    expect(bd.editarReporte).toHaveBeenCalledWith(expect.objectContaining({ latitud: null, longitud: null }));
  });

  it("responde 404 NO_ENCONTRADO si no existe o es de otro usuario", async () => {
    bd.editarReporte.mockResolvedValue({ resultado: "no_encontrado" });

    const res = await request(app).put("/reportes/99").set(tokenAna).send(cuerpoRampa);

    expect(res.status).toBe(404);
    expect(res.body.error.codigo).toBe("NO_ENCONTRADO");
  });

  it("responde 422 REPORTE_NO_EDITABLE si ya no está en Reportado o está cancelado", async () => {
    bd.editarReporte.mockResolvedValue({ resultado: "no_editable" });

    const res = await request(app).put("/reportes/7").set(tokenAna).send(cuerpoRampa);

    expect(res.status).toBe(422);
    expect(res.body.error.codigo).toBe("REPORTE_NO_EDITABLE");
  });

  it("responde 400 VALIDACION en id_categoria si la categoría no existe", async () => {
    bd.editarReporte.mockRejectedValue(Object.assign(new Error("llave foránea"), { code: "P2003" }));

    const res = await request(app).put("/reportes/7").set(tokenAna).send({ ...cuerpoRampa, id_categoria: 99 });

    expect(res.status).toBe(400);
    expect(res.body.error.campos).toEqual({ id_categoria: "No existe" });
  });

  it("responde 400 VALIDACION si falta un campo, sin llegar a la BD", async () => {
    const res = await request(app).put("/reportes/7").set(tokenAna).send({ titulo_reporte: "Solo el título" });

    expect(res.status).toBe(400);
    expect(Object.keys(res.body.error.campos)).toEqual(
      expect.arrayContaining(["descripcion_reporte", "id_categoria", "ubicacion_reporte"]),
    );
    expect(bd.editarReporte).not.toHaveBeenCalled();
  });

  it("responde 403 SIN_PERMISO si lo intenta un operador", async () => {
    const res = await request(app).put("/reportes/7").set(tokenOperador).send(cuerpoRampa);

    expect(res.status).toBe(403);
    expect(res.body.error.codigo).toBe("SIN_PERMISO");
    expect(bd.editarReporte).not.toHaveBeenCalled();
  });

  it("responde 401 NO_AUTENTICADO sin token", async () => {
    const res = await request(app).put("/reportes/7").send(cuerpoRampa);

    expect(res.status).toBe(401);
    expect(bd.editarReporte).not.toHaveBeenCalled();
  });
});

describe("PATCH /reportes/:id/cancelar", () => {
  const cancelado = { ...rampa, canceladoReporte: true, razonCancelacionReporte: "Ya lo repararon" };

  it("responde 200 con el reporte cancelado y la razón", async () => {
    bd.cancelarReporte.mockResolvedValue({ resultado: "ok", reporte: cancelado });

    const res = await request(app)
      .patch("/reportes/7/cancelar")
      .set(tokenAna)
      .send({ razon_cancelacion_reporte: "Ya lo repararon" });

    expect(res.status).toBe(200);
    expect(res.body.reporte.cancelado_reporte).toBe(true);
    expect(res.body.reporte.razon_cancelacion_reporte).toBe("Ya lo repararon");
    expect(bd.cancelarReporte).toHaveBeenCalledWith({ idReporte: 7, idUsuario: 5, razon: "Ya lo repararon" });
  });

  it.each([
    ["con el cuerpo vacío ({})", {}],
    ["sin cuerpo", undefined],
  ])("%s cancela sin razón (queda en null)", async (_caso, cuerpo) => {
    bd.cancelarReporte.mockResolvedValue({ resultado: "ok", reporte: { ...cancelado, razonCancelacionReporte: null } });

    const peticion = request(app).patch("/reportes/7/cancelar").set(tokenAna);
    const res = await (cuerpo === undefined ? peticion : peticion.send(cuerpo));

    expect(res.status).toBe(200);
    expect(bd.cancelarReporte).toHaveBeenCalledWith({ idReporte: 7, idUsuario: 5, razon: null });
  });

  it("responde 404 NO_ENCONTRADO si no existe o es de otro usuario", async () => {
    bd.cancelarReporte.mockResolvedValue({ resultado: "no_encontrado" });

    const res = await request(app).patch("/reportes/99/cancelar").set(tokenAna).send({});

    expect(res.status).toBe(404);
    expect(res.body.error.codigo).toBe("NO_ENCONTRADO");
  });

  it("responde 422 REPORTE_NO_EDITABLE si ya no está en Reportado o ya estaba cancelado", async () => {
    bd.cancelarReporte.mockResolvedValue({ resultado: "no_editable" });

    const res = await request(app).patch("/reportes/7/cancelar").set(tokenAna).send({});

    expect(res.status).toBe(422);
    expect(res.body.error.codigo).toBe("REPORTE_NO_EDITABLE");
  });

  it("responde 400 VALIDACION si la razón pasa de 2000 caracteres", async () => {
    const res = await request(app)
      .patch("/reportes/7/cancelar")
      .set(tokenAna)
      .send({ razon_cancelacion_reporte: "a".repeat(2001) });

    expect(res.status).toBe(400);
    expect(Object.keys(res.body.error.campos)).toEqual(["razon_cancelacion_reporte"]);
    expect(bd.cancelarReporte).not.toHaveBeenCalled();
  });

  it("responde 403 SIN_PERMISO si lo intenta un operador", async () => {
    const res = await request(app).patch("/reportes/7/cancelar").set(tokenOperador).send({});

    expect(res.status).toBe(403);
    expect(bd.cancelarReporte).not.toHaveBeenCalled();
  });

  it("responde 401 NO_AUTENTICADO sin token", async () => {
    const res = await request(app).patch("/reportes/7/cancelar").send({});

    expect(res.status).toBe(401);
    expect(bd.cancelarReporte).not.toHaveBeenCalled();
  });
});

describe("PATCH /reportes/:id/asignar", () => {
  const luis = { idUsuario: 12, nombreUsuario: "Luis Pérez" };
  const asignado = { ...rampa, operador: luis };

  it("responde 200 con el reporte y el operador asignado", async () => {
    bd.asignarReporte.mockResolvedValue({ actualizadas: 1, reporte: asignado });

    const res = await request(app).patch("/reportes/7/asignar").set(tokenOperador);

    expect(res.status).toBe(200);
    expect(res.body.reporte.operador).toEqual({ id_usuario: 12, nombre_usuario: "Luis Pérez" });
    expect(bd.asignarReporte).toHaveBeenCalledWith({ idReporte: 7, idOperador: 12 });
  });

  it("responde 200 sin cambios si ya era de ese mismo operador", async () => {
    bd.asignarReporte.mockResolvedValue({ actualizadas: 0, reporte: null });
    bd.obtenerReporte.mockResolvedValue(asignado);

    const res = await request(app).patch("/reportes/7/asignar").set(tokenOperador);

    expect(res.status).toBe(200);
    expect(res.body.reporte.operador.id_usuario).toBe(12);
  });

  it("responde 409 REPORTE_YA_ASIGNADO si otro operador lo tomó primero", async () => {
    bd.asignarReporte.mockResolvedValue({ actualizadas: 0, reporte: null });
    bd.obtenerReporte.mockResolvedValue({ ...rampa, operador: { idUsuario: 30, nombreUsuario: "Otra Operadora" } });

    const res = await request(app).patch("/reportes/7/asignar").set(tokenOperador);

    expect(res.status).toBe(409);
    expect(res.body.error.codigo).toBe("REPORTE_YA_ASIGNADO");
  });

  it.each([
    ["cancelado", { ...rampa, canceladoReporte: true }],
    ["Resuelto", { ...rampa, estado: { idEstado: 4, nombreEstado: "Resuelto", ordenEstado: 4 } }],
    // El creador lo canceló después de que este operador lo tomó
    ["cancelado aunque ya era suyo", { ...asignado, canceladoReporte: true }],
  ])("responde 422 REPORTE_NO_EDITABLE si está %s", async (_caso, reporte) => {
    bd.asignarReporte.mockResolvedValue({ actualizadas: 0, reporte: null });
    bd.obtenerReporte.mockResolvedValue(reporte);

    const res = await request(app).patch("/reportes/7/asignar").set(tokenOperador);

    expect(res.status).toBe(422);
    expect(res.body.error.codigo).toBe("REPORTE_NO_EDITABLE");
  });

  it("responde 404 NO_ENCONTRADO si no existe", async () => {
    bd.asignarReporte.mockResolvedValue({ actualizadas: 0, reporte: null });
    bd.obtenerReporte.mockResolvedValue(null);

    const res = await request(app).patch("/reportes/99/asignar").set(tokenOperador);

    expect(res.status).toBe(404);
    expect(res.body.error.codigo).toBe("NO_ENCONTRADO");
  });

  it("responde 403 SIN_PERMISO si lo intenta un usuario", async () => {
    const res = await request(app).patch("/reportes/7/asignar").set(tokenAna);

    expect(res.status).toBe(403);
    expect(res.body.error.codigo).toBe("SIN_PERMISO");
    expect(bd.asignarReporte).not.toHaveBeenCalled();
  });

  it("responde 401 NO_AUTENTICADO sin token", async () => {
    const res = await request(app).patch("/reportes/7/asignar");

    expect(res.status).toBe(401);
    expect(bd.asignarReporte).not.toHaveBeenCalled();
  });
});

describe("PATCH /reportes/:id/estado", () => {
  const ESTADOS = [
    { idEstado: 1, nombreEstado: "Reportado", ordenEstado: 1 },
    { idEstado: 2, nombreEstado: "En análisis", ordenEstado: 2 },
    { idEstado: 3, nombreEstado: "En atención", ordenEstado: 3 },
    { idEstado: 4, nombreEstado: "Resuelto", ordenEstado: 4 },
  ];
  const luis = { idUsuario: 12, nombreUsuario: "Luis Pérez" };
  const enEstado = (orden: number) => ({ ...rampa, operador: luis, estado: ESTADOS[orden - 1] });

  beforeEach(() => {
    bd.listarEstados.mockResolvedValue(ESTADOS);
  });

  it("responde 200 al pasar al estado siguiente y manda el comentario al historial", async () => {
    bd.obtenerReporte.mockResolvedValue(enEstado(1));
    bd.cambiarEstadoReporte.mockResolvedValue({ actualizadas: 1, reporte: enEstado(2) });

    const res = await request(app)
      .patch("/reportes/7/estado")
      .set(tokenOperador)
      .send({ id_estado: 2, descripcion_historial: "Se revisó en sitio" });

    expect(res.status).toBe(200);
    expect(res.body.reporte.estado).toEqual({ id_estado: 2, nombre_estado: "En análisis", orden_estado: 2 });
    expect(bd.cambiarEstadoReporte).toHaveBeenCalledWith({
      idReporte: 7,
      idUsuario: 12,
      idEstadoActual: 1,
      idEstadoNuevo: 2,
      descripcion: "Se revisó en sitio",
    });
  });

  it("sin comentario manda la descripción en null", async () => {
    bd.obtenerReporte.mockResolvedValue(enEstado(2));
    bd.cambiarEstadoReporte.mockResolvedValue({ actualizadas: 1, reporte: enEstado(3) });

    await request(app).patch("/reportes/7/estado").set(tokenOperador).send({ id_estado: 3 });

    expect(bd.cambiarEstadoReporte).toHaveBeenCalledWith(expect.objectContaining({ descripcion: null }));
  });

  it.each([
    ["se salta un paso", 1, 3],
    ["retrocede", 3, 2],
    ["regresa al inicio", 2, 1],
    ["ya está Resuelto", 4, 3],
  ])("responde 422 TRANSICION_INVALIDA si %s", async (_caso, actual, nuevo) => {
    bd.obtenerReporte.mockResolvedValue(enEstado(actual));

    const res = await request(app).patch("/reportes/7/estado").set(tokenOperador).send({ id_estado: nuevo });

    expect(res.status).toBe(422);
    expect(res.body.error.codigo).toBe("TRANSICION_INVALIDA");
    expect(bd.cambiarEstadoReporte).not.toHaveBeenCalled();
  });

  it("responde 200 al pasar a Resuelto si tiene foto de atención", async () => {
    bd.obtenerReporte.mockResolvedValue(enEstado(3));
    bd.contarEvidenciasPorTipo.mockResolvedValue({ reporte: 1, atencion: 1 });
    bd.cambiarEstadoReporte.mockResolvedValue({ actualizadas: 1, reporte: enEstado(4) });

    const res = await request(app).patch("/reportes/7/estado").set(tokenOperador).send({ id_estado: 4 });

    expect(res.status).toBe(200);
    expect(res.body.reporte.estado.id_estado).toBe(4);
    expect(bd.contarEvidenciasPorTipo).toHaveBeenCalledWith(7);
  });

  it("responde 422 FALTA_EVIDENCIA_ATENCION al pasar a Resuelto sin foto de atención", async () => {
    bd.obtenerReporte.mockResolvedValue(enEstado(3));
    bd.contarEvidenciasPorTipo.mockResolvedValue({ reporte: 2, atencion: 0 });

    const res = await request(app).patch("/reportes/7/estado").set(tokenOperador).send({ id_estado: 4 });

    expect(res.status).toBe(422);
    expect(res.body.error.codigo).toBe("FALTA_EVIDENCIA_ATENCION");
    expect(bd.cambiarEstadoReporte).not.toHaveBeenCalled();
  });

  it("no revisa las fotos si el estado nuevo no es Resuelto", async () => {
    bd.obtenerReporte.mockResolvedValue(enEstado(2));
    bd.cambiarEstadoReporte.mockResolvedValue({ actualizadas: 1, reporte: enEstado(3) });

    await request(app).patch("/reportes/7/estado").set(tokenOperador).send({ id_estado: 3 });

    expect(bd.contarEvidenciasPorTipo).not.toHaveBeenCalled();
  });

  it("responde 409 ESTADO_DESACTUALIZADO si ya está en el estado que se pide (doble clic)", async () => {
    bd.obtenerReporte.mockResolvedValue(enEstado(2));

    const res = await request(app).patch("/reportes/7/estado").set(tokenOperador).send({ id_estado: 2 });

    expect(res.status).toBe(409);
    expect(res.body.error.codigo).toBe("ESTADO_DESACTUALIZADO");
    expect(bd.cambiarEstadoReporte).not.toHaveBeenCalled();
  });

  it("responde 409 ESTADO_DESACTUALIZADO si otro cambio se adelantó antes del UPDATE", async () => {
    bd.obtenerReporte.mockResolvedValue(enEstado(1));
    bd.cambiarEstadoReporte.mockResolvedValue({ actualizadas: 0, reporte: null });

    const res = await request(app).patch("/reportes/7/estado").set(tokenOperador).send({ id_estado: 2 });

    expect(res.status).toBe(409);
    expect(res.body.error.codigo).toBe("ESTADO_DESACTUALIZADO");
  });

  it("responde 403 SIN_PERMISO si el operador no es el asignado", async () => {
    bd.obtenerReporte.mockResolvedValue({ ...enEstado(1), operador: { idUsuario: 30, nombreUsuario: "Otra Operadora" } });

    const res = await request(app).patch("/reportes/7/estado").set(tokenOperador).send({ id_estado: 2 });

    expect(res.status).toBe(403);
    expect(res.body.error.codigo).toBe("SIN_PERMISO");
  });

  it("responde 403 SIN_PERMISO si nadie ha tomado el reporte", async () => {
    bd.obtenerReporte.mockResolvedValue({ ...rampa, operador: null });

    const res = await request(app).patch("/reportes/7/estado").set(tokenOperador).send({ id_estado: 2 });

    expect(res.status).toBe(403);
  });

  it("responde 422 REPORTE_NO_EDITABLE si está cancelado", async () => {
    bd.obtenerReporte.mockResolvedValue({ ...enEstado(1), canceladoReporte: true });

    const res = await request(app).patch("/reportes/7/estado").set(tokenOperador).send({ id_estado: 2 });

    expect(res.status).toBe(422);
    expect(res.body.error.codigo).toBe("REPORTE_NO_EDITABLE");
  });

  it("responde 400 VALIDACION si el estado no existe", async () => {
    bd.obtenerReporte.mockResolvedValue(enEstado(1));

    const res = await request(app).patch("/reportes/7/estado").set(tokenOperador).send({ id_estado: 9 });

    expect(res.status).toBe(400);
    expect(res.body.error.campos).toEqual({ id_estado: "No existe" });
  });

  it("responde 400 VALIDACION si falta id_estado, sin llegar a la BD", async () => {
    const res = await request(app).patch("/reportes/7/estado").set(tokenOperador).send({});

    expect(res.status).toBe(400);
    expect(Object.keys(res.body.error.campos)).toEqual(["id_estado"]);
    expect(bd.obtenerReporte).not.toHaveBeenCalled();
  });

  it("responde 404 NO_ENCONTRADO si no existe", async () => {
    bd.obtenerReporte.mockResolvedValue(null);

    const res = await request(app).patch("/reportes/99/estado").set(tokenOperador).send({ id_estado: 2 });

    expect(res.status).toBe(404);
  });

  it("responde 403 SIN_PERMISO si lo intenta un usuario", async () => {
    const res = await request(app).patch("/reportes/7/estado").set(tokenAna).send({ id_estado: 2 });

    expect(res.status).toBe(403);
    expect(bd.obtenerReporte).not.toHaveBeenCalled();
  });

  it("responde 401 NO_AUTENTICADO sin token", async () => {
    const res = await request(app).patch("/reportes/7/estado").send({ id_estado: 2 });

    expect(res.status).toBe(401);
  });
});

describe("POST /reportes/:id/acciones", () => {
  const fila = {
    idHistorial: 140,
    tipoHistorial: "accion_correctiva",
    descripcionHistorial: "Se colocó una rampa temporal",
    creacionHistorial: new Date("2026-11-30T18:00:00Z"),
    estadoAnterior: null,
    estadoNuevo: null,
    usuario: { idUsuario: 12, nombreUsuario: "Luis Pérez" },
  };

  it("responde 201 con el renglón del historial", async () => {
    bd.registrarAccionCorrectiva.mockResolvedValue({ resultado: "ok", historial: fila });

    const res = await request(app)
      .post("/reportes/7/acciones")
      .set(tokenOperador)
      .send({ descripcion_historial: "Se colocó una rampa temporal" });

    expect(res.status).toBe(201);
    expect(res.body.historial).toEqual({
      id_historial: 140,
      tipo_historial: "accion_correctiva",
      estado_anterior: null,
      estado_nuevo: null,
      descripcion_historial: "Se colocó una rampa temporal",
      creacion_historial: "2026-11-30T18:00:00.000Z",
      usuario: { id_usuario: 12, nombre_usuario: "Luis Pérez" },
    });
    expect(bd.registrarAccionCorrectiva).toHaveBeenCalledWith({
      idReporte: 7,
      idOperador: 12,
      descripcion: "Se colocó una rampa temporal",
    });
  });

  it.each([
    ["no_encontrado", 404, "NO_ENCONTRADO"],
    ["sin_permiso", 403, "SIN_PERMISO"],
    ["no_editable", 422, "REPORTE_NO_EDITABLE"],
  ])("si la BD responde %s responde %i %s", async (resultado, status, codigo) => {
    bd.registrarAccionCorrectiva.mockResolvedValue({ resultado });

    const res = await request(app)
      .post("/reportes/7/acciones")
      .set(tokenOperador)
      .send({ descripcion_historial: "Se colocó una rampa temporal" });

    expect(res.status).toBe(status);
    expect(res.body.error.codigo).toBe(codigo);
  });

  it("responde 400 VALIDACION sin descripción, sin llegar a la BD", async () => {
    const res = await request(app).post("/reportes/7/acciones").set(tokenOperador).send({});

    expect(res.status).toBe(400);
    expect(Object.keys(res.body.error.campos)).toEqual(["descripcion_historial"]);
    expect(bd.registrarAccionCorrectiva).not.toHaveBeenCalled();
  });

  it("responde 403 SIN_PERMISO si lo intenta un usuario", async () => {
    const res = await request(app)
      .post("/reportes/7/acciones")
      .set(tokenAna)
      .send({ descripcion_historial: "Se colocó una rampa temporal" });

    expect(res.status).toBe(403);
    expect(bd.registrarAccionCorrectiva).not.toHaveBeenCalled();
  });

  it("responde 401 NO_AUTENTICADO sin token", async () => {
    const res = await request(app).post("/reportes/7/acciones").send({ descripcion_historial: "Algo" });

    expect(res.status).toBe(401);
  });
});
