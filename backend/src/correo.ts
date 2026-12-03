// El envio de correos es por medio de Resend, por su API HTTPS. No se usa SMTP porque DigitalOcean bloquea esos puertos en los droplets.
// Sin RESEND_API_KEY y fuera de producción, el correo no se manda: El codigo se imprime en la consola, para probar en local sin cuenta de Resend y sin gastar los correos del dia.

const URL_RESEND = "https://api.resend.com/emails";
// Si Resend no responde en este tiempo, se da por fallido y la persona puede intentar de nuevo
export const ESPERA_RESEND_MS = 10_000;
const REMITENTE_POR_DEFECTO = "Waypoint <no-responder@waypoint.lifestyle>";

export class CorreoNoEnviadoError extends Error {
  constructor(detalle: string) {
    super(`No se pudo mandar el correo: ${detalle}`);
    this.name = "CorreoNoEnviadoError";
  }
}

// El nombre lo escribe la persona al registrarse, asi que se escapa antes de meterlo al HTML del correo
function escaparHtml(texto: string): string {
  return texto
    .replaceAll("&", "&amp;")
    .replaceAll("<", "&lt;")
    .replaceAll(">", "&gt;")
    .replaceAll('"', "&quot;")
    .replaceAll("'", "&#39;");
}

type DatosCodigo = { correo: string; nombre: string; codigo: string; minutos: number };

// El correo va en texto y en HTML: Algunos lectores de correo solo muestran el texto
export function armarCorreoCodigo({ nombre, codigo, minutos }: DatosCodigo) {
  const asunto = `Tu código de Waypoint: ${codigo}`;
  const texto =
    `Hola, ${nombre}:\n\n` +
    `Tu código para terminar de crear tu cuenta en Waypoint es:\n\n${codigo}\n\n` +
    `Vence en ${minutos} minutos. Si no fuiste tú, ignora este correo: la cuenta no se crea sin el código.\n`;
  const html =
    `<p>Hola, ${escaparHtml(nombre)}:</p>` +
    `<p>Tu código para terminar de crear tu cuenta en Waypoint es:</p>` +
    `<p style="font-size:28px;font-weight:bold;letter-spacing:6px">${codigo}</p>` +
    `<p>Vence en ${minutos} minutos. Si no fuiste tú, ignora este correo: la cuenta no se crea sin el código.</p>`;
  return { asunto, texto, html };
}

// Manda el codigo de verificacion, lanza CorreoNoEnviadoError si no se pudo, para que la ruta responda
// 503 y no se quede guardado un registro cuyo codigo nunca llego.
export async function enviarCodigo(datos: DatosCodigo): Promise<void> {
  const llave = process.env.RESEND_API_KEY;
  const { asunto, texto, html } = armarCorreoCodigo(datos);

  if (!llave) {
    // En el servidor sin llave es un error de configuracion por lo que nadie podria crear su cuenta
    if (process.env.NODE_ENV === "production") throw new CorreoNoEnviadoError("falta RESEND_API_KEY");
    console.log(`[correo] Sin RESEND_API_KEY, no se manda. Código para ${datos.correo}: ${datos.codigo}`);
    return;
  }

  let respuesta: Response;
  try {
    respuesta = await fetch(URL_RESEND, {
      method: "POST",
      headers: { Authorization: `Bearer ${llave}`, "Content-Type": "application/json" },
      body: JSON.stringify({
        from: process.env.CORREO_REMITENTE || REMITENTE_POR_DEFECTO,
        to: [datos.correo],
        subject: asunto,
        text: texto,
        html,
      }),
      signal: AbortSignal.timeout(ESPERA_RESEND_MS),
    });
  } catch (error) {
    // Sin red, DNS caido o se paso el tiempo
    throw new CorreoNoEnviadoError(`Resend no respondió (${error instanceof Error ? error.message : String(error)})`);
  }

  if (!respuesta.ok) {
    // El cuerpo de Resend explica el motivo. Va a la consola, nunca a la app
    const detalle = await respuesta.text().catch(() => "");
    throw new CorreoNoEnviadoError(`Resend respondió ${respuesta.status} ${detalle.slice(0, 300)}`);
  }
}
