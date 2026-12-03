// El envio de correos es por medio de Resend, por su API HTTPS. No se usa SMTP porque DigitalOcean bloquea esos puertos en los droplets.
// Sin RESEND_API_KEY y fuera de producción, el correo no se manda: El codigo se imprime en la consola, para probar en local sin cuenta de Resend y sin gastar los correos del dia.

import { readFileSync } from "node:fs";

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
  // Solo el primer nombre en el saludo, como en una conversación
  const primerNombre = nombre.trim().split(/\s+/)[0] || nombre;
  const asunto = `Tu código de Waypoint: ${codigo}`;
  const texto =
    `Hola, ${primerNombre}. Este es tu código:\n\n${codigo}\n\n` +
    `Vence en ${minutos} minutos. Escríbelo en la app, en la pantalla donde te lo pidió, para terminar de crear tu cuenta. ` +
    `Si se te pasa el tiempo, ahí mismo puedes pedir otro.\n\n` +
    `¿No fuiste tú? Ignora este correo.\n\n` +
    `Waypoint · Correo automático, no lo respondas.\n`;
  const html = htmlCorreoCodigo(escaparHtml(primerNombre), codigo, minutos);
  return { asunto, texto, html };
}

// Colores de la app
const COLORES = {
  suelo: "#E8E8E3",
  placa: "#F8F8F5",
  tinta: "#1A1B18",
  tinta2: "#54554E",
  linea: "#C9C9C1",
  linea2: "#7A7C73",
  guia: "#D9B654",
  claro: "#F4F4EE",
  dockTexto: "#C9CAC2",
};

// Fuente de la app.
const FUENTE = "'Atkinson Hyperlegible Next','Atkinson Hyperlegible',Arial,Helvetica,sans-serif";

// El logo va adjunto dentro del correo (cid:) y no enlazado a una URL
export const LOGO_CID = "logo-waypoint";
let logoBase64: string | undefined;
function leerLogo(): string {
  logoBase64 ??= readFileSync(new URL("../recursos/logo-correo.png", import.meta.url)).toString("base64");
  return logoBase64;
}

function punto(tamano: number, estilo: string): string {
  return `<div style="width:${tamano}px;height:${tamano}px;border-radius:${tamano}px;font-size:0;line-height:0;${estilo}">&nbsp;</div>`;
}

// Diseño del correo
function htmlCorreoCodigo(nombre: string, codigo: string, minutos: number): string {
  const c = COLORES;
  const etiqueta = `font-size:13px;line-height:18px;color:${c.tinta2};padding-top:10px;`;
  return `<!doctype html>
<html lang="es">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<meta name="color-scheme" content="light">
<meta name="supported-color-schemes" content="light">
<title>Tu código de Waypoint</title>
</head>
<body style="margin:0;padding:0;background:${c.suelo};">
<div style="display:none;max-height:0;overflow:hidden;">Tu código es ${codigo}. Vence en ${minutos} minutos.</div>
<table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="background:${c.suelo};">
<tr><td align="center" style="padding:24px 12px 32px;">
<table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="max-width:560px;font-family:${FUENTE};">

<tr><td style="background:${c.tinta};border-radius:22px;padding:28px 28px 34px;">
<table role="presentation" cellpadding="0" cellspacing="0"><tr>
<td style="vertical-align:middle;"><img src="cid:${LOGO_CID}" width="48" height="48" alt="" style="display:block;border:0;border-radius:10px;"></td>
<td style="vertical-align:middle;padding-left:12px;color:${c.claro};font-size:21px;font-weight:700;letter-spacing:-0.3px;">Waypoint</td>
</tr></table>
<p style="margin:34px 0 0;color:${c.guia};font-size:13px;font-weight:700;letter-spacing:2px;text-transform:uppercase;">Verifica tu correo</p>
<p style="margin:8px 0 0;color:${c.claro};font-size:30px;font-weight:700;line-height:36px;letter-spacing:-0.5px;">Hola, ${nombre}.<br>Este es tu código.</p>
<table role="presentation" cellpadding="0" cellspacing="0" style="margin-top:22px;"><tr>
<td style="border-bottom:6px solid ${c.guia};padding:0 2px 8px;color:${c.claro};font-size:46px;font-weight:700;line-height:52px;letter-spacing:12px;">${codigo}</td>
</tr></table>
<p style="margin:16px 0 0;color:${c.dockTexto};font-size:16px;line-height:24px;">Vence en ${minutos} minutos.</p>
</td></tr>

<tr><td style="padding:30px 28px 6px;">
<table role="presentation" width="100%" cellpadding="0" cellspacing="0"><tr>
<td width="14" style="vertical-align:middle;">${punto(14, `background:${c.linea2};`)}</td>
<td style="vertical-align:middle;padding:0 8px;"><div style="height:3px;background:${c.guia};font-size:0;line-height:0;">&nbsp;</div></td>
<td width="24" style="vertical-align:middle;">${punto(24, `background:${c.guia};`)}</td>
<td style="vertical-align:middle;padding:0 8px;"><div style="height:0;border-top:3px dashed ${c.linea};font-size:0;line-height:0;">&nbsp;</div></td>
<td width="14" style="vertical-align:middle;">${punto(14, `border:3px solid ${c.linea2};width:8px;height:8px;`)}</td>
</tr></table>
<table role="presentation" width="100%" cellpadding="0" cellspacing="0"><tr>
<td width="33%" align="left" style="${etiqueta}">Te registraste</td>
<td width="34%" align="center" style="${etiqueta}color:${c.tinta};font-weight:700;">Escribe el código</td>
<td width="33%" align="right" style="${etiqueta}">Tu cuenta</td>
</tr></table>
</td></tr>

<tr><td style="padding:22px 28px 0;color:${c.tinta};font-size:17px;line-height:27px;">
<p style="margin:0;">Escríbelo en la app, en la pantalla donde te lo pidió, para terminar de crear tu cuenta. Si se te pasa el tiempo, ahí mismo puedes pedir otro.</p>
<p style="margin:16px 0 0;color:${c.tinta2};font-size:15px;line-height:24px;">¿No fuiste tú? Ignora este correo.</p>
</td></tr>

<tr><td style="padding:30px 28px 0;">
<div style="height:1px;background:${c.linea};font-size:0;line-height:0;">&nbsp;</div>
<p style="margin:14px 0 0;color:${c.tinta2};font-size:13px;line-height:20px;">Waypoint · Correo automático, no lo respondas.</p>
</td></tr>

</table>
</td></tr>
</table>
</body>
</html>`;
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
        // El logo que usa el HTML con cid:
        attachments: [{ filename: "waypoint.png", content: leerLogo(), content_id: LOGO_CID }],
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
