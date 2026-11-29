// Revisión de la sanitización (#35): casos borde que no cubre tests/sanitizacion.test.ts.
// Las de los bloques "huecos encontrados en la revision" fallaban antes de corregir
// src/middlewares/sanitizacion.ts; el comentario de cada una explica qué pasaba.
import express from "express";
import request from "supertest";
import { describe, expect, it } from "vitest";
import { JsonDemasiadoProfundoError, limpiarTexto, PROFUNDIDAD_MAXIMA, sanitizar, sanitizarValor } from "../src/middlewares/sanitizacion";

// Misma cadena que app.ts: primero se lee el JSON y luego se limpia
function crearApp() {
  const app = express();
  app.use(express.json());
  app.use(sanitizar);
  app.post("/eco", (req, res) => {
    res.json({ body: req.body ?? null });
  });
  return app;
}

// Los puntos de código de un texto: si una prueba falla, el mensaje muestra qué carácter quedó
const puntos = (texto: string) =>
  Array.from(texto).map((caracter) => `U+${caracter.codePointAt(0)!.toString(16).toUpperCase().padStart(4, "0")}`);

function anidar(fondo: unknown, niveles: number): unknown {
  let valor = fondo;
  for (let i = 0; i < niveles; i++) valor = { a: valor };
  return valor;
}

describe("limpiarTexto: casos que ya funcionan", () => {
  it("quita etiquetas en mayusculas y con saltos de linea entre los atributos", () => {
    expect(limpiarTexto("<SCRIPT>x</SCRIPT>")).toBe("x");
    expect(limpiarTexto("<img\nsrc=x\nonerror=alert(1)>Rampa")).toBe("Rampa");
  });

  it("un invisible metido dentro de una etiqueta no la salva: se quita antes que las etiquetas", () => {
    expect(limpiarTexto("<scr\u200Bipt>x</script>")).toBe("x");
  });

  it("un retorno de carro suelto se vuelve salto de linea, y en una sola linea un espacio", () => {
    expect(limpiarTexto("a\rb")).toBe("a\nb");
    expect(limpiarTexto("a\rb", { multilinea: false })).toBe("a b");
  });

  it("en una sola linea el tabulador tambien se vuelve espacio; en varias lineas se conserva", () => {
    expect(limpiarTexto("a\tb", { multilinea: false })).toBe("a b");
    expect(limpiarTexto("a\tb")).toBe("a\tb");
  });

  it("quita el NEL (U+0085) y el DEL (U+007F), que tambien son de control", () => {
    expect(limpiarTexto("a\u0085b\u007Fc")).toBe("abc");
  });
});

describe("limpiarTexto: huecos encontrados en la revision", () => {
  // Antes: la normalización NFC solo se hacía ANTES de quitar invisibles, controles y etiquetas. Si uno
  // de ellos separaba una letra de su acento, al quitarlo quedaban "e" + "´" sin unir, y solo una
  // segunda pasada los unía en "é" (limpiarTexto no era idempotente, aunque su comentario lo decía).
  it.each([
    ["un invisible", "e\u200B\u0301"],
    ["una etiqueta", "e<b>\u0301"],
    ["un caracter de control", "e\u0000\u0301"],
  ])("es idempotente aunque %s separe una letra de su acento", (_caso, entrada) => {
    const una = limpiarTexto(entrada);
    expect(puntos(limpiarTexto(una))).toEqual(puntos(una));
    expect(una).toBe("é");
  });

  // Antes: INVISIBLES incluía U+200D (ZWJ), que es justo el que une los emojis compuestos. En una app de
  // accesibilidad "persona en silla de ruedas" o "persona con bastón" quedaban partidos en dos emojis.
  it.each([
    ["mujer en silla de ruedas", "\u{1F469}\u200D\u{1F9BD}"],
    ["persona con baston", "\u{1F9D1}\u200D\u{1F9AF}"],
    ["persona en silla de ruedas electrica", "\u{1F9D1}\u200D\u{1F9BC}"],
  ])("respeta el emoji compuesto %s", (_caso, emoji) => {
    expect(puntos(limpiarTexto(`Acceso para ${emoji}`))).toEqual(puntos(`Acceso para ${emoji}`));
  });

  // Antes: se quitaban las marcas de dirección LRM y RLM (U+200E, U+200F) pero no la marca árabe ALM
  // (U+061C), que hace lo mismo, ni los caracteres de etiqueta (U+E0000 a U+E007F), que no se ven y
  // sirven para esconder texto.
  it.each([
    ["la marca de direccion arabe ALM (U+061C)", "\u061C"],
    ["un caracter de etiqueta invisible (U+E0041)", "\u{E0041}"],
  ])("quita %s", (_caso, caracter) => {
    expect(puntos(limpiarTexto(`Ram${caracter}pa`))).toEqual(puntos("Rampa"));
  });

  // Antes: en una sola línea (títulos) solo se cambiaban \n y \t por espacio. Los separadores de línea
  // y de párrafo de Unicode (U+2028, U+2029) pasaban y el título se veía en dos líneas.
  it.each([
    ["U+2028", "\u2028"],
    ["U+2029", "\u2029"],
  ])("en una sola linea el separador %s tambien se vuelve espacio", (_caso, separador) => {
    expect(limpiarTexto(`Rampa${separador}rota`, { multilinea: false })).toBe("Rampa rota");
  });
});

describe("sanitizarValor: casos que ya funcionan", () => {
  it("el limite de profundidad tambien cuenta los arreglos", () => {
    let arreglos: unknown = "fondo";
    for (let i = 0; i < PROFUNDIDAD_MAXIMA + 1; i++) arreglos = [arreglos];
    expect(() => sanitizarValor(arreglos)).toThrow(JsonDemasiadoProfundoError);
  });

  it("quita las llaves peligrosas tambien en objetos anidados dentro de arreglos", () => {
    const body = JSON.parse('{"lista":[{"__proto__":{"esAdmin":true},"titulo":"<b>ok</b>"}]}');
    expect(sanitizarValor(body)).toEqual({ lista: [{ titulo: "ok" }] });
    expect(({} as Record<string, unknown>).esAdmin).toBeUndefined();
  });

  it("una etiqueta escrita con escapes unicode del JSON tambien se quita", async () => {
    const res = await request(crearApp())
      .post("/eco")
      .set("Content-Type", "application/json")
      .send('{"titulo":"\\u003cscript\\u003ealert(1)\\u003c/script\\u003eRampa"}');
    expect(res.body.body).toEqual({ titulo: "alert(1)Rampa" });
  });
});

describe("sanitizarValor: huecos encontrados en la revision", () => {
  // Antes: para no tocar las contraseñas, sanitizarValor copiaba TAL CUAL todo lo que colgaba de una
  // llave que empieza con "contrasena", aunque no fuera texto. Así pasaba un JSON de cualquier
  // profundidad y un __proto__ dentro no se descartaba. No hacía daño porque validar() exige texto en
  // esos campos, pero sanitizar no cumplía lo que promete.
  it(`un JSON con mas de ${PROFUNDIDAD_MAXIMA} niveles bajo una llave contrasena* tambien responde 400`, async () => {
    const res = await request(crearApp())
      .post("/eco")
      .send({ contrasena_usuario: anidar("fondo", PROFUNDIDAD_MAXIMA + 2) as object });
    expect(res.status).toBe(400);
  });

  it("dentro de una llave contrasena* tambien se descarta __proto__", () => {
    const body = JSON.parse('{"contrasena_usuario":{"__proto__":{"esAdmin":true}}}');
    const limpio = sanitizarValor(body) as { contrasena_usuario: object };
    expect(Object.prototype.hasOwnProperty.call(limpio.contrasena_usuario, "__proto__")).toBe(false);
  });

  it("una contraseña de texto sigue sin tocarse, aunque traiga etiquetas o espacios", () => {
    expect(sanitizarValor({ contrasena_usuario: " <b>clave</b> " })).toEqual({ contrasena_usuario: " <b>clave</b> " });
  });

  // Antes: este 400 no traía `campos`, aunque el contrato dice que todo 400 VALIDACION lo lleva
  it(`el 400 por mas de ${PROFUNDIDAD_MAXIMA} niveles trae campos vacio, como los demas 400 VALIDACION`, async () => {
    const res = await request(crearApp()).post("/eco").send(anidar("fondo", PROFUNDIDAD_MAXIMA + 1) as object);
    expect(res.status).toBe(400);
    expect(res.body.error).toMatchObject({ codigo: "VALIDACION", campos: {} });
  });
});

describe("limpiarTexto: emojis y banderas que deben quedar intactos", () => {
  it.each([
    ["con tono de piel", "\u{1F469}\u{1F3FD}\u200D\u{1F9BD}"],
    ["con selector de emoji (bandera arcoiris)", "\u{1F3F3}\uFE0F\u200D\u{1F308}"],
    ["familia de tres", "\u{1F468}\u200D\u{1F469}\u200D\u{1F467}"],
    ["bandera de Escocia (caracteres de etiqueta)", "\u{1F3F4}\u{E0067}\u{E0062}\u{E0073}\u{E0063}\u{E0074}\u{E007F}"],
  ])("conserva el emoji %s", (_caso, emoji) => {
    expect(puntos(limpiarTexto(`Rampa ${emoji}`))).toEqual(puntos(`Rampa ${emoji}`));
  });

  it("quita un ZWJ que no está entre dos emojis", () => {
    expect(limpiarTexto("ad\u200Dmin")).toBe("admin");
    expect(limpiarTexto("\u{1F9D1}\u200D")).toBe("\u{1F9D1}");
  });
});
