// Revisión de la validación (#34) y del formato de error: límites exactos, tipos equivocados y
// valores "falsos" (0, "") que no deben confundirse con "no vino". Complementa tests/validacion.test.ts.
import express from "express";
import request from "supertest";
import { describe, expect, it } from "vitest";
import { enviarError } from "../src/errores";
import { esquemas } from "../src/middlewares/esquemas";
import { sanitizar } from "../src/middlewares/sanitizacion";
import { validar } from "../src/middlewares/validacion";

// Una app con las rutas del contrato que solo devuelve lo que dejó la validación
function crearApp() {
  const app = express();
  app.use(express.json({ limit: "20kb" }));
  app.use(sanitizar);
  const eco = (req: express.Request, res: express.Response) => {
    res.json({ validado: req.validado, body: req.body });
  };
  app.post("/auth/registro", validar(esquemas.registro), eco);
  app.put("/auth/usuario", validar(esquemas.actualizarUsuario), eco);
  app.post("/reportes", validar(esquemas.crearReporte), eco);
  app.get("/reportes", validar(esquemas.listarReportes), eco);
  app.patch("/reportes/:id/cancelar", validar(esquemas.cancelarReporte), eco);
  app.patch("/reportes/:id/estado", validar(esquemas.cambiarEstado), eco);
  return app;
}

const app = crearApp();

const reporteValido = {
  titulo_reporte: "Rampa rota",
  descripcion_reporte: "La rampa de la entrada norte tiene una grieta.",
  id_categoria: 1,
  ubicacion_reporte: "Edificio 1",
  latitud_reporte: 21.91356,
  longitud_reporte: -102.31502,
};

const registroValido = { nombre_usuario: "Ana", correo_usuario: "ana@correo.com", contrasena_usuario: "Contrasena123" };

describe("paginacion: limites exactos", () => {
  it.each([
    ["limite=1", { limite: 1 }],
    ["limite=100", { limite: 100 }],
    ["limite=%205%20", { limite: 5 }],
    ["limite=007", { limite: 7 }],
    ["desde=4294967295", { desde: 4_294_967_295 }],
    ["orden=%20creacion%20", { orden: "creacion" }],
  ])("acepta ?%s", async (query, esperado) => {
    const res = await request(app).get(`/reportes?${query}`);
    expect(res.status).toBe(200);
    expect(res.body.validado.query).toEqual(esperado);
  });

  it.each([
    ["desde=4294967296", "desde"],
    ["limite=%2B5", "limite"],
    ["limite=5.0", "limite"],
    ["limite=0x10", "limite"],
    ["limite=1&limite=", "limite"],
  ])("rechaza ?%s", async (query, campo) => {
    const res = await request(app).get(`/reportes?${query}`);
    expect(res.status).toBe(400);
    expect(res.body.error.campos).toHaveProperty(campo);
  });

  it("un texto de busqueda que solo trae HTML queda vacio y no filtra", async () => {
    const res = await request(app).get(`/reportes?q=${encodeURIComponent("<b></b>")}`);
    expect(res.status).toBe(200);
    expect(res.body.validado.query).toEqual({});
  });
});

describe("ids en el cuerpo: tipos equivocados", () => {
  it.each([
    ["3", 3],
    [" 3 ", 3],
  ])("acepta id_categoria = %j como numero", async (valor, esperado) => {
    const res = await request(app).post("/reportes").send({ ...reporteValido, id_categoria: valor });
    expect(res.status).toBe(200);
    expect(res.body.body.id_categoria).toBe(esperado);
  });

  it.each([[[]], [{}], [false], [1e3], [Number.MAX_SAFE_INTEGER + 2], ["3a"], [" "]])(
    "rechaza id_estado = %j con Formato invalido",
    async (valor) => {
      const res = await request(app).patch("/reportes/7/estado").send({ id_estado: valor });
      expect(res.status).toBe(400);
      expect(res.body.error.campos).toEqual({ id_estado: "Formato inválido" });
    },
  );

  it("id_estado null es obligatorio, no formato", async () => {
    const res = await request(app).patch("/reportes/7/estado").send({ id_estado: null });
    expect(res.body.error.campos).toEqual({ id_estado: "Es obligatorio" });
  });
});

describe("valores falsos que no significan 'no vino'", () => {
  it("las coordenadas 0, 0 (ecuador y meridiano) se aceptan", async () => {
    const res = await request(app).post("/reportes").send({ ...reporteValido, latitud_reporte: 0, longitud_reporte: 0 });
    expect(res.status).toBe(200);
    expect(res.body.body).toMatchObject({ latitud_reporte: 0, longitud_reporte: 0 });
  });

  it("latitud 0 sin longitud sigue siendo un error de coordenadas juntas", async () => {
    const res = await request(app).post("/reportes").send({ ...reporteValido, latitud_reporte: 0, longitud_reporte: null });
    expect(res.status).toBe(400);
    expect(res.body.error.campos).toEqual({ longitud_reporte: "Va junto con la latitud" });
  });

  it("un campo nulable con un tipo equivocado es error, no se vuelve null", async () => {
    const res = await request(app).patch("/reportes/7/cancelar").send({ razon_cancelacion_reporte: 5 });
    expect(res.status).toBe(400);
    expect(res.body.error.campos).toEqual({ razon_cancelacion_reporte: "Formato inválido" });
  });

  it("un comentario que solo trae HTML queda en null al cambiar de estado", async () => {
    const res = await request(app).patch("/reportes/7/estado").send({ id_estado: 2, descripcion_historial: "<b></b>" });
    expect(res.status).toBe(200);
    expect(res.body.body).toEqual({ id_estado: 2, descripcion_historial: null });
  });
});

describe("largos exactos", () => {
  it("el largo se cuenta despues de unir los acentos: 200 letras con acento escrito aparte caben en el titulo", async () => {
    const res = await request(app).post("/reportes").send({ ...reporteValido, titulo_reporte: "é".repeat(200) });
    expect(res.status).toBe(200);
    expect(res.body.body.titulo_reporte).toBe("é".repeat(200));
  });

  it("un titulo que solo trae caracteres invisibles es obligatorio", async () => {
    const res = await request(app).post("/reportes").send({ ...reporteValido, titulo_reporte: "​​" });
    expect(res.body.error.campos).toEqual({ titulo_reporte: "Es obligatorio" });
  });

  it("el comentario del cambio de estado acepta 2000 caracteres y rechaza 2001", async () => {
    const justo = await request(app).patch("/reportes/7/estado").send({ id_estado: 2, descripcion_historial: "a".repeat(2000) });
    expect(justo.status).toBe(200);
    const pasado = await request(app).patch("/reportes/7/estado").send({ id_estado: 2, descripcion_historial: "a".repeat(2001) });
    expect(pasado.body.error.campos).toEqual({ descripcion_historial: "Máximo 2000 caracteres" });
  });

  it("el correo acepta 200 caracteres y rechaza 201", async () => {
    const dominio = "@correo.com";
    const justo = "a".repeat(200 - dominio.length) + dominio;
    expect((await request(app).post("/auth/registro").send({ ...registroValido, correo_usuario: justo })).status).toBe(200);
    const pasado = "a" + justo;
    const res = await request(app).post("/auth/registro").send({ ...registroValido, correo_usuario: pasado });
    expect(res.body.error.campos).toEqual({ correo_usuario: "Formato inválido" });
  });

  it.each([
    ["36 enes (72 bytes)", "ñ".repeat(36), true],
    ["18 emojis (72 bytes)", "😀".repeat(18), true],
    ["19 emojis (76 bytes)", "😀".repeat(19), false],
    ["71 letras y una ene (73 bytes)", "a".repeat(71) + "ñ", false],
  ])("la contrasena nueva con %s: acepta = %s", async (_caso, contrasena, acepta) => {
    const res = await request(app).post("/auth/registro").send({ ...registroValido, contrasena_usuario: contrasena });
    expect(res.status).toBe(acepta ? 200 : 400);
  });
});

describe("PUT /auth/usuario: casos borde", () => {
  it("un nombre que solo trae HTML cuenta como no enviado: pide el nombre o la contrasena", async () => {
    const res = await request(app).put("/auth/usuario").send({ nombre_usuario: "<b></b>" });
    expect(res.status).toBe(400);
    expect(res.body.error.campos).toEqual({ nombre_usuario: "Manda el nombre o la contraseña nueva" });
  });

  it("la contrasena nueva vacia con la actual llena pide la nueva", async () => {
    const res = await request(app).put("/auth/usuario").send({ contrasena_actual: "vieja", contrasena_nueva: "" });
    expect(res.body.error.campos).toEqual({ contrasena_nueva: "Es obligatoria para cambiar la contraseña" });
  });
});

describe("enviarError", () => {
  it("responde con el estado y el formato { error: { codigo, mensaje } } de docs/api.md", async () => {
    const mini = express();
    mini.get("/x", (_req, res) => {
      enviarError(res, 409, "REPORTE_YA_ASIGNADO", "Otro operador lo tomó primero");
    });
    const res = await request(mini).get("/x");
    expect(res.status).toBe(409);
    expect(res.headers["content-type"]).toMatch(/application\/json/);
    expect(res.body).toEqual({ error: { codigo: "REPORTE_YA_ASIGNADO", mensaje: "Otro operador lo tomó primero" } });
  });
});
