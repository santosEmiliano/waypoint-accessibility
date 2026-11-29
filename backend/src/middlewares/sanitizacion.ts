// Limpieza del texto que llega a la API (#35). Está documentada en docs/validacion-sanitizacion.md.
//
// La sanitización no reemplaza a las consultas parametrizadas: la defensa contra la inyección SQL
// es que todas las consultas pasan por Prisma, que manda los valores aparte del SQL. Esto quita lo
// que nunca debería venir en un texto escrito por una persona.
import type { NextFunction, Request, Response } from "express";
import { enviarError } from "../errores";

// Más niveles que esto en el JSON no tienen sentido en esta API y solo servirían para gastar CPU
export const PROFUNDIDAD_MAXIMA = 5;

// Llaves que en JavaScript pueden cambiar el prototipo de todos los objetos (prototype pollution)
const LLAVES_PELIGROSAS = new Set(["__proto__", "constructor", "prototype"]);

// Caracteres de control (el byte nulo, el escape de terminal, etc.), salvo el tabulador y los saltos de línea
const CONTROL = /[\u0000-\u0008\u000B\u000C\u000E-\u001F\u007F-\u009F]/g;
// Caracteres invisibles: de ancho cero y los que invierten la dirección del texto (pueden disfrazar
// un texto para que se lea distinto de lo que dice), incluida la marca árabe ALM (U+061C).
// No incluye U+200D (ZWJ): ese une los emojis compuestos y se trata aparte.
const INVISIBLES = /[\u061C\u200B\u200C\u200E\u200F\u202A-\u202E\u2060-\u2064\u2066-\u2069\uFEFF]/g;
// El ZWJ (U+200D) se conserva solo entre dos emojis, como en "persona en silla de ruedas" (U+1F9D1 U+200D U+1F9BD).
// Entre el primer emoji y el ZWJ puede ir un tono de piel o el selector de emoji (U+FE0F).
const ZWJ_SUELTO = /(?<!\p{Extended_Pictographic}[\u{1F3FB}-\u{1F3FF}\uFE0F]?)\u200D|\u200D(?!\p{Extended_Pictographic})/gu;
// Caracteres de etiqueta (U+E0000 a U+E007F): no se ven y sirven para esconder texto. Solo tienen uso
// legítimo dentro de una bandera de región, como la de Escocia (U+1F3F4 + etiquetas + U+E007F), que se conserva.
const ETIQUETAS_UNICODE = /(\u{1F3F4}[\u{E0020}-\u{E007E}]+\u{E007F})|[\u{E0000}-\u{E007F}]/gu;
// Separadores de línea y de párrafo de Unicode: se tratan como un salto de línea normal
const SALTOS = /\r\n?|[\u2028\u2029]/g;
// Etiquetas HTML: un "<" seguido de una letra o de "/letra", hasta el ">". Así "rampa < 2 m" no se toca
const ETIQUETA_HTML = /<\/?[a-zA-Z][^<>]*>/g;
// Un comentario HTML, que puede esconder etiquetas. Si no se cierra, llega hasta el final del texto
// (así lo lee el navegador). Sin el `|$`, un texto con muchos "<!--" sin cerrar hacía que la búsqueda
// recorriera el resto del texto desde cada uno y tardara segundos (ReDoS).
const COMENTARIO_HTML = /<!--[\s\S]*?(?:-->|$)/g;
// Vueltas de limpieza. Una etiqueta escondida dentro de otra ("<scr<b>ipt>") necesita dos; si después
// de estas todavía queda algo que parece etiqueta, se quitan los "<" y ">" sueltos.
const VUELTAS_MAXIMAS = 5;

export type OpcionesLimpieza = {
  // true: conserva los saltos de línea (descripciones). false: los cambia por un espacio (títulos)
  multilinea?: boolean;
};

// Limpia un texto. Es idempotente: limpiarlo dos veces da lo mismo que una.
export function limpiarTexto(texto: string, { multilinea = true }: OpcionesLimpieza = {}): string {
  let limpio = texto
    .normalize("NFC")
    .replace(SALTOS, "\n")
    .replace(CONTROL, "")
    .replace(INVISIBLES, "")
    .replace(ZWJ_SUELTO, "")
    .replace(ETIQUETAS_UNICODE, (_etiqueta, bandera?: string) => bandera ?? "");

  // Se repite porque quitar una etiqueta puede juntar los pedazos de otra: "<scr<b>ipt>".
  // Con un tope: cientos de etiquetas anidadas a propósito harían cientos de vueltas sobre todo el texto.
  let anterior = "";
  for (let vuelta = 0; vuelta < VUELTAS_MAXIMAS && limpio !== anterior; vuelta++) {
    anterior = limpio;
    limpio = limpio.replace(COMENTARIO_HTML, "").replace(ETIQUETA_HTML, "");
  }
  if (limpio !== anterior && limpio.replace(COMENTARIO_HTML, "").replace(ETIQUETA_HTML, "") !== limpio) {
    limpio = limpio.replace(/[<>]/g, "");
  }

  if (!multilinea) limpio = limpio.replace(/[\n\t]+/g, " ");
  // Otra vez NFC: si lo que se quitó separaba una letra de su acento ("e", invisible, "´"), aquí se
  // vuelven a unir. Sin esto, limpiar dos veces no daba lo mismo que una.
  return limpio.normalize("NFC");
}

// Las contraseñas no se limpian: quitarles caracteres cambiaría la contraseña que eligió la persona
function esContrasena(llave: string): boolean {
  return llave.startsWith("contrasena");
}

export class JsonDemasiadoProfundoError extends Error {
  constructor() {
    super(`El JSON no puede tener más de ${PROFUNDIDAD_MAXIMA} niveles`);
    this.name = "JsonDemasiadoProfundoError";
  }
}

// Recorre el valor y devuelve una copia limpia: limpia los textos, quita las llaves peligrosas y
// rechaza un JSON demasiado anidado. No modifica el original.
export function sanitizarValor(valor: unknown, profundidad = 0): unknown {
  if (typeof valor === "string") return limpiarTexto(valor);
  if (valor === null || typeof valor !== "object") return valor;
  if (profundidad >= PROFUNDIDAD_MAXIMA) throw new JsonDemasiadoProfundoError();

  if (Array.isArray(valor)) return valor.map((elemento) => sanitizarValor(elemento, profundidad + 1));

  // Se arma un objeto nuevo copiando solo las llaves seguras. Copiar "__proto__" con una asignación
  // normal cambiaría el prototipo del objeto nuevo, por eso se descarta antes.
  const limpio: Record<string, unknown> = {};
  for (const [llave, contenido] of Object.entries(valor)) {
    if (LLAVES_PELIGROSAS.has(llave)) continue;
    // Solo se deja tal cual si es texto: un objeto en un campo de contraseña se revisa como todo lo
    // demás (profundidad y llaves peligrosas)
    const esTextoDeContrasena = esContrasena(llave) && typeof contenido === "string";
    limpio[llave] = esTextoDeContrasena ? contenido : sanitizarValor(contenido, profundidad + 1);
  }
  return limpio;
}

// Middleware global: va justo después de express.json() y antes de las rutas.
// Limpia el cuerpo de la petición. La query y los parámetros los limpia la validación (validar),
// porque en Express 5 `req.query` se vuelve a leer de la URL cada vez y no se puede reemplazar.
export function sanitizar(req: Request, res: Response, next: NextFunction) {
  if (req.body === undefined) return next();
  try {
    req.body = sanitizarValor(req.body);
  } catch (error) {
    if (error instanceof JsonDemasiadoProfundoError) {
      // Con `campos` (vacío) como cualquier otro 400 VALIDACION del contrato
      return res.status(400).json({ error: { codigo: "VALIDACION", mensaje: error.message, campos: {} } });
    }
    throw error;
  }
  next();
}
