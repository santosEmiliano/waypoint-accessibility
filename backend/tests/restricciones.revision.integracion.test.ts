// Revisión de las restricciones de la BD REAL (#51), saltándose la API y las funciones de src/db,
// directo con Prisma: casos que no cubre tests/restricciones.integracion.test.ts.
// Si la BD no está disponible se saltan solas, igual que las demás pruebas de integración.
import { afterAll, beforeAll, describe, expect, it } from "vitest";
import { guardarEvidencia, LARGO_MAXIMO_RUTA } from "../src/db/evidencias";
import { prisma } from "../src/db/prisma";
import { crearReporte } from "../src/db/reportes";

async function hayBd(): Promise<boolean> {
  try {
    await prisma.$queryRaw`SELECT 1`;
    return (await prisma.estado.count()) === 4 && (await prisma.categoria.count()) >= 1;
  } catch {
    return false;
  }
}

const disponible = await hayBd();
const marca = `prueba-restricciones-revision-${Date.now()}`;

// Borra lo que creó este archivo. Primero lee los ids (una lectura normal no bloquea nada) y luego
// borra por llave primaria: un DELETE con LIKE recorre el índice y bloquea filas de las otras pruebas
// que corren en paralelo, y MySQL lo corta como deadlock. Si aun así hay uno (P2034), lo reintenta.
async function reintentar(paso: () => Promise<unknown>) {
  for (let intento = 1; ; intento++) {
    try {
      await paso();
      return;
    } catch (error) {
      if ((error as { code?: unknown }).code !== "P2034" || intento === 3) throw error;
      await new Promise((resolve) => setTimeout(resolve, 100 * intento));
    }
  }
}

async function limpiarPorCorreo(prefijo: string) {
  const usuarios = await prisma.usuario.findMany({ where: { correoUsuario: { startsWith: prefijo } }, select: { idUsuario: true } });
  const idsUsuarios = usuarios.map((usuario) => usuario.idUsuario);
  if (idsUsuarios.length === 0) return;
  const reportes = await prisma.reporte.findMany({ where: { idUsuario: { in: idsUsuarios } }, select: { idReporte: true } });
  const idsReportes = reportes.map((reporte) => reporte.idReporte);
  const [evidencias, historial] = await Promise.all([
    prisma.evidencia.findMany({ where: { idReporte: { in: idsReportes } }, select: { idEvidencia: true } }),
    prisma.historial.findMany({ where: { idReporte: { in: idsReportes } }, select: { idHistorial: true } }),
  ]);
  await reintentar(() => prisma.evidencia.deleteMany({ where: { idEvidencia: { in: evidencias.map((fila) => fila.idEvidencia) } } }));
  await reintentar(() => prisma.historial.deleteMany({ where: { idHistorial: { in: historial.map((fila) => fila.idHistorial) } } }));
  await reintentar(() => prisma.reporte.deleteMany({ where: { idReporte: { in: idsReportes } } }));
  await reintentar(() => prisma.usuario.deleteMany({ where: { idUsuario: { in: idsUsuarios } } }));
}

describe.skipIf(!disponible)("restricciones: revision (BD real)", () => {
  let idUsuario: number;
  let idRolUsuario: number;
  let idCategoria: number;
  let idReporte: number;
  let estadoInicial: number;
  let correos = 0;

  const reporteValido = () => ({
    idUsuario,
    idCategoria,
    idEstado: estadoInicial,
    tituloReporte: marca,
    descripcionReporte: "d",
    ubicacionReporte: "u",
  });
  const usuarioValido = () => ({
    nombreUsuario: "X",
    correoUsuario: `${marca}-${++correos}@prueba.test`,
    contrasenaUsuario: "x",
    idRol: idRolUsuario,
  });

  beforeAll(async () => {
    idRolUsuario = (await prisma.rol.findUniqueOrThrow({ where: { nombreRol: "usuario" } })).idRol;
    idUsuario = (
      await prisma.usuario.create({
        data: { nombreUsuario: "Restricciones", correoUsuario: `${marca}@prueba.test`, contrasenaUsuario: "x", idRol: idRolUsuario },
      })
    ).idUsuario;
    idCategoria = (await prisma.categoria.findFirstOrThrow()).idCategoria;
    estadoInicial = (await prisma.estado.findUniqueOrThrow({ where: { ordenEstado: 1 } })).idEstado;
    idReporte = (await crearReporte({ idUsuario, titulo: marca, descripcion: "d", idCategoria, ubicacion: "u" })).idReporte;
  });

  afterAll(async () => {
    await limpiarPorCorreo(marca);
    await prisma.$disconnect();
  });

  describe("casos que ya funcionan", () => {
    it("rechaza un correo sin nada despues de la arroba", async () => {
      await expect(prisma.usuario.create({ data: { ...usuarioValido(), correoUsuario: `${marca}-x@` } })).rejects.toThrow(
        "chk_usuarios_correo",
      );
    });

    it("acepta un reporte sin coordenadas, y uno cancelado con su razon", async () => {
      await expect(prisma.reporte.create({ data: { ...reporteValido(), latitudReporte: null, longitudReporte: null } })).resolves.toBeDefined();
      await expect(
        prisma.reporte.create({ data: { ...reporteValido(), canceladoReporte: true, razonCancelacionReporte: "Ya lo repararon" } }),
      ).resolves.toBeDefined();
    });

    it("la BD no recorta en silencio un texto mas largo que la columna (modo estricto)", async () => {
      await expect(prisma.reporte.create({ data: { ...reporteValido(), tituloReporte: "a".repeat(201) } })).rejects.toThrow();
      await expect(prisma.usuario.create({ data: { ...usuarioValido(), nombreUsuario: "a".repeat(101) } })).rejects.toThrow();
    });

    it(`una ruta de evidencia de ${LARGO_MAXIMO_RUTA} caracteres se guarda completa`, async () => {
      const prefijo = `/uploads/${marca}-`;
      const ruta = prefijo + "a".repeat(LARGO_MAXIMO_RUTA - prefijo.length);
      const evidencia = await guardarEvidencia({ idReporte, idUsuario, tipo: "reporte", ruta });
      expect(evidencia.rutaEvidencia).toBe(ruta);
      await expect(guardarEvidencia({ idReporte, idUsuario, tipo: "reporte", ruta: `${ruta}b` })).rejects.toThrow(/ruta/);
    });

    it("un historial con un estado que no existe lo rechaza la llave foranea", async () => {
      await expect(
        prisma.historial.create({ data: { idReporte, idUsuario, tipoHistorial: "creacion", idEstadoNuevo: 250 } }),
      ).rejects.toThrow();
    });
  });
});
