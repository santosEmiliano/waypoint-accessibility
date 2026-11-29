// La migración correo_y_textos contra la BD REAL (MySQL de docker compose, ya migrada y con la semilla):
// el correo distingue acentos y la ß (pero no mayúsculas), y los textos obligatorios no aceptan
// ningún tipo de espacio en blanco solo. Antes de la migración estas pruebas fallaban.
// Si la BD no está disponible se saltan solas.
import { afterAll, beforeAll, describe, expect, it } from "vitest";
import { prisma } from "../src/db/prisma";
import { buscarUsuarioPorCorreo, CorreoDuplicadoError, crearUsuario } from "../src/db/usuarios";

async function hayBd(): Promise<boolean> {
  try {
    await prisma.$queryRaw`SELECT 1`;
    return (await prisma.estado.count()) === 4 && (await prisma.categoria.count()) >= 1;
  } catch {
    return false;
  }
}

const disponible = await hayBd();
const marca = `prueba-correo-textos-${Date.now()}`;
const HASH = "$2b$12$abcdefghijklmnopqrstuuJ1Q7kD7mMuYQK5m7T0n2C3b4d5e6f7g";
const NBSP = " ";

describe.skipIf(!disponible)("correo y textos obligatorios (BD real)", () => {
  let idUsuario: number;
  let idCategoria: number;
  let idEstado: number;
  let idReporte: number;

  const reporteValido = () => ({
    idUsuario,
    idCategoria,
    idEstado,
    tituloReporte: marca,
    descripcionReporte: "d",
    ubicacionReporte: "u",
  });

  beforeAll(async () => {
    const usuario = await crearUsuario({ nombre: "Prueba", correo: `${marca}@prueba.test`, contrasenaHash: HASH });
    idUsuario = usuario.idUsuario;
    idCategoria = (await prisma.categoria.findFirstOrThrow()).idCategoria;
    idEstado = (await prisma.estado.findUniqueOrThrow({ where: { ordenEstado: 1 } })).idEstado;
    idReporte = (await prisma.reporte.create({ data: reporteValido() })).idReporte;
  });

  afterAll(async () => {
    const usuarios = await prisma.usuario.findMany({ where: { correoUsuario: { startsWith: marca } }, select: { idUsuario: true } });
    const ids = usuarios.map((u) => u.idUsuario);
    const reportes = await prisma.reporte.findMany({ where: { idUsuario: { in: ids } }, select: { idReporte: true } });
    const idsReportes = reportes.map((r) => r.idReporte);
    await prisma.historial.deleteMany({ where: { idReporte: { in: idsReportes } } });
    await prisma.evidencia.deleteMany({ where: { idReporte: { in: idsReportes } } });
    await prisma.reporte.deleteMany({ where: { idReporte: { in: idsReportes } } });
    await prisma.usuario.deleteMany({ where: { idUsuario: { in: ids } } });
    await prisma.$disconnect();
  });

  describe("correos que solo difieren en un acento o en la ß", () => {
    it("buscar el correo sin acento no devuelve la cuenta del correo con acento", async () => {
      await crearUsuario({ nombre: "José", correo: `${marca}-josé@prueba.test`, contrasenaHash: HASH });
      expect(await buscarUsuarioPorCorreo(`${marca}-jose@prueba.test`)).toBeNull();
    });

    it("se puede registrar el correo sin acento aunque exista el que lleva acento", async () => {
      await crearUsuario({ nombre: "Inés", correo: `${marca}-inés@prueba.test`, contrasenaHash: HASH });
      await expect(crearUsuario({ nombre: "Ines", correo: `${marca}-ines@prueba.test`, contrasenaHash: HASH })).resolves.toMatchObject({
        correoUsuario: `${marca}-ines@prueba.test`,
      });
    });

    it("straße y strasse son correos distintos", async () => {
      await crearUsuario({ nombre: "Strasse", correo: `${marca}-strasse@prueba.test`, contrasenaHash: HASH });
      expect(await buscarUsuarioPorCorreo(`${marca}-straße@prueba.test`)).toBeNull();
    });

    it("las mayúsculas siguen sin importar: el mismo correo en mayúsculas es repetido", async () => {
      // Se salta normalizarCorreo para probar la columna, no la función
      await prisma.usuario.create({
        data: { nombreUsuario: "Ana", correoUsuario: `${marca}-ana@prueba.test`, contrasenaUsuario: HASH, idRol: (await prisma.rol.findFirstOrThrow()).idRol },
      });
      const repetido = prisma.usuario.create({
        data: { nombreUsuario: "Ana", correoUsuario: `${marca}-ANA@PRUEBA.TEST`, contrasenaUsuario: HASH, idRol: (await prisma.rol.findFirstOrThrow()).idRol },
      });
      await expect(repetido).rejects.toMatchObject({ code: "P2002" });
    });

    it("crearUsuario sigue avisando del correo repetido", async () => {
      await expect(crearUsuario({ nombre: "Otra", correo: `${marca}@PRUEBA.test`, contrasenaHash: HASH })).rejects.toBeInstanceOf(CorreoDuplicadoError);
    });
  });

  describe("textos obligatorios con solo espacios en blanco de cualquier tipo", () => {
    it.each<[string, () => Promise<unknown>, string]>([
      ["un título de solo un tabulador", () => prisma.reporte.create({ data: { ...reporteValido(), tituloReporte: "\t" } }), "chk_reportes_titulo"],
      ["un título de solo saltos de línea", () => prisma.reporte.create({ data: { ...reporteValido(), tituloReporte: "\r\n\n" } }), "chk_reportes_titulo"],
      ["un título de solo espacios de no separación", () => prisma.reporte.create({ data: { ...reporteValido(), tituloReporte: NBSP + NBSP } }), "chk_reportes_titulo"],
      ["una descripción de solo espacios y tabuladores", () => prisma.reporte.create({ data: { ...reporteValido(), descripcionReporte: " \t " } }), "chk_reportes_descripcion"],
      ["una ubicación de solo un salto de línea", () => prisma.reporte.create({ data: { ...reporteValido(), ubicacionReporte: "\n" } }), "chk_reportes_ubicacion"],
      [
        "un nombre de usuario de solo un tabulador",
        async () =>
          prisma.usuario.create({
            data: { nombreUsuario: "\t", correoUsuario: `${marca}-tab@prueba.test`, contrasenaUsuario: HASH, idRol: (await prisma.rol.findFirstOrThrow()).idRol },
          }),
        "chk_usuarios_nombre",
      ],
      [
        "una ruta de evidencia de solo un salto de línea",
        () => prisma.evidencia.create({ data: { idReporte, idUsuario, tipoEvidencia: "reporte", rutaEvidencia: "\n" } }),
        "chk_evidencias_ruta",
      ],
      [
        "una acción correctiva de solo un salto de línea",
        () => prisma.historial.create({ data: { idReporte, idUsuario, tipoHistorial: "accion_correctiva", descripcionHistorial: "\n" } }),
        "chk_historial_accion_descripcion",
      ],
    ])("rechaza %s", async (_caso, intento, restriccion) => {
      await expect(intento()).rejects.toThrow(restriccion);
    });

    it("sigue aceptando un texto normal con espacios, tabuladores y saltos de línea alrededor", async () => {
      const creado = await prisma.reporte.create({ data: { ...reporteValido(), tituloReporte: ` \t${marca}\n`, descripcionReporte: "Línea 1\nLínea 2" } });
      expect(creado.descripcionReporte).toBe("Línea 1\nLínea 2");
    });
  });
});
