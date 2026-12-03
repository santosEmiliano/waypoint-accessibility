// Envío del código por correo (src/correo.ts). Sin internet: fetch se simula
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { armarCorreoCodigo, CorreoNoEnviadoError, enviarCodigo, LOGO_CID } from "../src/correo";

const datos = { correo: "ana@ejemplo.com", nombre: "Ana López", codigo: "042817", minutos: 10 };

const fetchFalso = vi.fn();

beforeEach(() => {
  fetchFalso.mockReset();
  vi.stubGlobal("fetch", fetchFalso);
  vi.stubEnv("RESEND_API_KEY", "re_llave_de_prueba");
  vi.stubEnv("CORREO_REMITENTE", "");
  vi.stubEnv("NODE_ENV", "test");
});

afterEach(() => {
  vi.unstubAllGlobals();
  vi.unstubAllEnvs();
  vi.restoreAllMocks();
});

describe("enviarCodigo con RESEND_API_KEY", () => {
  it("manda el código a Resend con la llave, el remitente del dominio y el correo de la persona", async () => {
    fetchFalso.mockResolvedValue(new Response(JSON.stringify({ id: "abc" }), { status: 200 }));

    await enviarCodigo(datos);

    expect(fetchFalso).toHaveBeenCalledOnce();
    const [url, opciones] = fetchFalso.mock.calls[0];
    expect(url).toBe("https://api.resend.com/emails");
    expect(opciones.method).toBe("POST");
    expect(opciones.headers.Authorization).toBe("Bearer re_llave_de_prueba");
    const cuerpo = JSON.parse(opciones.body);
    expect(cuerpo.from).toBe("Waypoint <no-responder@waypoint.lifestyle>");
    expect(cuerpo.to).toEqual(["ana@ejemplo.com"]);
    expect(cuerpo.subject).toContain("042817");
    expect(cuerpo.text).toContain("042817");
    expect(cuerpo.html).toContain("042817");
  });

  it("adjunta el logo dentro del correo y el HTML lo usa con cid:", async () => {
    fetchFalso.mockResolvedValue(new Response("{}", { status: 200 }));

    await enviarCodigo(datos);

    const cuerpo = JSON.parse(fetchFalso.mock.calls[0][1].body);
    expect(cuerpo.attachments).toHaveLength(1);
    expect(cuerpo.attachments[0].content_id).toBe(LOGO_CID);
    // Es un PNG en base64 (los PNG empiezan con los bytes 89 50 4E 47)
    expect(Buffer.from(cuerpo.attachments[0].content, "base64").subarray(0, 4).toString("hex")).toBe("89504e47");
    expect(cuerpo.html).toContain(`cid:${LOGO_CID}`);
  });

  it("usa CORREO_REMITENTE si está en el .env", async () => {
    vi.stubEnv("CORREO_REMITENTE", "Pruebas <pruebas@waypoint.lifestyle>");
    fetchFalso.mockResolvedValue(new Response("{}", { status: 200 }));

    await enviarCodigo(datos);

    expect(JSON.parse(fetchFalso.mock.calls[0][1].body).from).toBe("Pruebas <pruebas@waypoint.lifestyle>");
  });

  it("lanza CorreoNoEnviadoError si Resend responde un error, con su motivo y sin la llave", async () => {
    fetchFalso.mockResolvedValue(new Response('{"message":"The domain is not verified"}', { status: 403 }));

    const error = await enviarCodigo(datos).catch((e) => e);

    expect(error).toBeInstanceOf(CorreoNoEnviadoError);
    expect(error.message).toContain("403");
    expect(error.message).toContain("The domain is not verified");
    expect(error.message).not.toContain("re_llave_de_prueba");
  });

  it("lanza CorreoNoEnviadoError si Resend no responde (sin red o se pasó el tiempo)", async () => {
    fetchFalso.mockRejectedValue(new Error("The operation was aborted due to timeout"));

    await expect(enviarCodigo(datos)).rejects.toBeInstanceOf(CorreoNoEnviadoError);
  });
});

describe("enviarCodigo sin RESEND_API_KEY", () => {
  beforeEach(() => vi.stubEnv("RESEND_API_KEY", ""));

  it("en desarrollo no llama a Resend: imprime el código en la consola", async () => {
    const consola = vi.spyOn(console, "log").mockImplementation(() => {});

    await enviarCodigo(datos);

    expect(fetchFalso).not.toHaveBeenCalled();
    expect(consola).toHaveBeenCalledWith(expect.stringContaining("042817"));
    expect(consola).toHaveBeenCalledWith(expect.stringContaining("ana@ejemplo.com"));
  });

  it("en producción lanza CorreoNoEnviadoError: sin llave nadie podría crear su cuenta", async () => {
    vi.stubEnv("NODE_ENV", "production");

    await expect(enviarCodigo(datos)).rejects.toBeInstanceOf(CorreoNoEnviadoError);
    expect(fetchFalso).not.toHaveBeenCalled();
  });
});

describe("armarCorreoCodigo", () => {
  it("escapa el nombre en el HTML, porque lo escribe la persona", () => {
    // Sin espacios, porque el saludo solo usa el primer nombre
    const { html, texto } = armarCorreoCodigo({ ...datos, nombre: '<img/src=x/onerror="alert(1)">' });

    // El único <img> es el del logo, no el del nombre
    expect(html).not.toContain("<img/src=x");
    expect(html).toContain("&lt;img/src=x/onerror=&quot;alert(1)&quot;&gt;");
    // En el texto plano no hace falta escapar
    expect(texto).toContain("<img/src=x");
  });

  it("saluda solo con el primer nombre", () => {
    const { html, texto } = armarCorreoCodigo({ ...datos, nombre: "  Ana   López Díaz " });

    expect(texto).toContain("Hola, Ana.");
    expect(html).toContain("Hola, Ana.");
    expect(html).not.toContain("López");
  });

  it("dice cuántos minutos dura el código", () => {
    const { texto, html } = armarCorreoCodigo(datos);

    expect(texto).toContain("10 minutos");
    expect(html).toContain("10 minutos");
  });
});
