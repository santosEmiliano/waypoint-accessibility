// editarReporte y registrarAccionCorrectiva contra la BD REAL (MySQL de docker compose, ya migrada
// y con la semilla). Si la BD no está disponible se saltan solas.
import { afterAll, beforeAll, describe, expect, it } from "vitest";
import { prisma } from "../src/db/prisma";
import { listarHistorial } from "../src/db/historial";
import {
  asignarReporte,
  cambiarEstadoReporte,
  cancelarReporte,
  crearReporte,
  editarReporte,
  registrarAccionCorrectiva,
} from "../src/db/reportes";

async function hayBd(): Promise<boolean> {
  try {
    await prisma.$queryRaw`SELECT 1`;
    return (await prisma.estado.count()) === 4 && (await prisma.categoria.count()) >= 2;
  } catch {
    return false;
  }
}

const disponible = await hayBd();
const marca = `prueba-edicion-${Date.now()}`;

describe.skipIf(!disponible)("editarReporte y registrarAccionCorrectiva (BD real)", () => {
  let idUsuario: number;
  let idOtroUsuario: number;
  let idOperador: number;
  let idOtroOperador: number;
  let categorias: number[];
  const estados: Record<number, number> = {};

  const datosBase = () => ({
    idUsuario,
    titulo: marca,
    descripcion: "Descripción original",
    idCategoria: categorias[0],
    ubicacion: "Edificio 1",
  });

  const nuevoReporte = () => crearReporte(datosBase());

  // Deja el reporte asignado al operador y en el estado con ese orden
  async function reporteEnEstado(orden: number) {
    const reporte = await nuevoReporte();
    await asignarReporte({ idReporte: reporte.idReporte, idOperador });
    for (let actual = 1; actual < orden; actual++) {
      await cambiarEstadoReporte({
        idReporte: reporte.idReporte,
        idUsuario: idOperador,
        idEstadoActual: estados[actual],
        idEstadoNuevo: estados[actual + 1],
      });
    }
    return reporte.idReporte;
  }

  async function crearUsuario(sufijo: string, nombreRol: string) {
    const rol = await prisma.rol.findUniqueOrThrow({ where: { nombreRol } });
    const usuario = await prisma.usuario.create({
      data: { nombreUsuario: sufijo, correoUsuario: `${marca}-${sufijo}@prueba.test`, contrasenaUsuario: "x", idRol: rol.idRol },
    });
    return usuario.idUsuario;
  }

  beforeAll(async () => {
    idUsuario = await crearUsuario("u1", "usuario");
    idOtroUsuario = await crearUsuario("u2", "usuario");
    idOperador = await crearUsuario("o1", "operador");
    idOtroOperador = await crearUsuario("o2", "operador");
    categorias = (await prisma.categoria.findMany({ take: 2, orderBy: { idCategoria: "asc" } })).map((c) => c.idCategoria);
    for (const estado of await prisma.estado.findMany()) estados[estado.ordenEstado] = estado.idEstado;
  });

  afterAll(async () => {
    const ids = (await prisma.reporte.findMany({ where: { tituloReporte: { startsWith: marca } }, select: { idReporte: true } })).map(
      (r) => r.idReporte,
    );
    await prisma.historial.deleteMany({ where: { idReporte: { in: ids } } });
    await prisma.reporte.deleteMany({ where: { idReporte: { in: ids } } });
    await prisma.usuario.deleteMany({ where: { idUsuario: { in: [idUsuario, idOtroUsuario, idOperador, idOtroOperador] } } });
    await prisma.$disconnect();
  });

  describe("editarReporte", () => {
    it("el dueño edita en Reportado: cambia todo, recorta y escribe el historial `edicion`", async () => {
      const { idReporte } = await nuevoReporte();
      const res = await editarReporte({
        idReporte,
        idUsuario,
        titulo: `${marca} editado  `,
        descripcion: "  Nueva descripción",
        idCategoria: categorias[1],
        ubicacion: "Edificio 2",
        latitud: 21.91356,
        longitud: -102.31502,
      });

      expect(res.resultado).toBe("ok");
      if (res.resultado !== "ok") return;
      expect(res.reporte.tituloReporte).toBe(`${marca} editado`);
      expect(res.reporte.descripcionReporte).toBe("Nueva descripción");
      expect(res.reporte.categoria.idCategoria).toBe(categorias[1]);
      expect(Number(res.reporte.latitudReporte)).toBeCloseTo(21.91356, 6);

      const historial = await listarHistorial(idReporte);
      expect(historial.map((h) => h.tipoHistorial)).toEqual(["creacion", "edicion"]);
      expect(historial[1].usuario.idUsuario).toBe(idUsuario);
    });

    it("sin coordenadas, las que tenía quedan en null (se manda el reporte completo)", async () => {
      const { idReporte } = await crearReporte({ ...datosBase(), latitud: 21.9, longitud: -102.3 });
      const res = await editarReporte({ ...datosBase(), idReporte });
      expect(res.resultado === "ok" && res.reporte.latitudReporte).toBeNull();
    });

    it("el reporte de otro usuario responde no_encontrado y no cambia nada", async () => {
      const { idReporte } = await nuevoReporte();
      const res = await editarReporte({ ...datosBase(), idUsuario: idOtroUsuario, idReporte, titulo: "ajeno" });
      expect(res.resultado).toBe("no_encontrado");
      expect((await prisma.reporte.findUniqueOrThrow({ where: { idReporte } })).tituloReporte).toBe(marca);
      expect(await prisma.historial.count({ where: { idReporte } })).toBe(1);
    });

    it("un id que no existe responde no_encontrado", async () => {
      expect((await editarReporte({ ...datosBase(), idReporte: 4_000_000_000 })).resultado).toBe("no_encontrado");
    });

    it("fuera de Reportado responde no_editable y no escribe historial", async () => {
      const idReporte = await reporteEnEstado(2);
      const antes = await prisma.historial.count({ where: { idReporte } });
      const res = await editarReporte({ ...datosBase(), idReporte, titulo: `${marca} tarde` });
      expect(res.resultado).toBe("no_editable");
      expect(await prisma.historial.count({ where: { idReporte } })).toBe(antes);
    });

    it("un reporte cancelado responde no_editable", async () => {
      const { idReporte } = await nuevoReporte();
      await cancelarReporte({ idReporte, idUsuario });
      expect((await editarReporte({ ...datosBase(), idReporte })).resultado).toBe("no_editable");
    });

    it("con solo la latitud lanza un error sin tocar la BD", async () => {
      const { idReporte } = await nuevoReporte();
      await expect(editarReporte({ ...datosBase(), idReporte, latitud: 21.9 })).rejects.toThrow(/juntas/);
      expect(await prisma.historial.count({ where: { idReporte } })).toBe(1);
    });

    it("con una categoría que no existe lanza el error de la BD y no deja nada a medias", async () => {
      const { idReporte } = await nuevoReporte();
      await expect(editarReporte({ ...datosBase(), idReporte, idCategoria: 250 })).rejects.toThrow();
      expect((await prisma.reporte.findUniqueOrThrow({ where: { idReporte } })).idCategoria).toBe(categorias[0]);
      expect(await prisma.historial.count({ where: { idReporte } })).toBe(1);
    });
  });

  describe("registrarAccionCorrectiva", () => {
    it.each([2, 3])("el operador asignado la registra en el estado con orden %i, justo después de cambiarlo", async (orden) => {
      // Mismo segundo que el último cambio: el UPDATE que bloquea la fila no cambia ningún valor visible,
      // y aun así debe contar la fila
      const idReporte = await reporteEnEstado(orden);
      const res = await registrarAccionCorrectiva({ idReporte, idOperador, descripcion: "  Se colocó una rampa temporal " });

      expect(res.resultado).toBe("ok");
      if (res.resultado !== "ok") return;
      expect(res.historial.tipoHistorial).toBe("accion_correctiva");
      expect(res.historial.descripcionHistorial).toBe("Se colocó una rampa temporal");
      expect(res.historial.estadoAnterior).toBeNull();
      expect(res.historial.estadoNuevo).toBeNull();
      expect(res.historial.usuario.idUsuario).toBe(idOperador);

      const reporte = await prisma.reporte.findUniqueOrThrow({ where: { idReporte }, include: { estado: true } });
      expect(reporte.estado.ordenEstado).toBe(orden);
    });

    it("en Reportado o Resuelto responde no_editable", async () => {
      const reportado = await reporteEnEstado(1);
      expect((await registrarAccionCorrectiva({ idReporte: reportado, idOperador, descripcion: "x" })).resultado).toBe(
        "no_editable",
      );
      const resuelto = await reporteEnEstado(4);
      expect((await registrarAccionCorrectiva({ idReporte: resuelto, idOperador, descripcion: "x" })).resultado).toBe(
        "no_editable",
      );
      expect(await prisma.historial.count({ where: { idReporte: resuelto, tipoHistorial: "accion_correctiva" } })).toBe(0);
    });

    it("otro operador responde sin_permiso", async () => {
      const idReporte = await reporteEnEstado(2);
      const res = await registrarAccionCorrectiva({ idReporte, idOperador: idOtroOperador, descripcion: "x" });
      expect(res.resultado).toBe("sin_permiso");
    });

    it("un reporte sin operador responde sin_permiso", async () => {
      const { idReporte } = await nuevoReporte();
      expect((await registrarAccionCorrectiva({ idReporte, idOperador, descripcion: "x" })).resultado).toBe("sin_permiso");
    });

    it("un id que no existe responde no_encontrado", async () => {
      expect(
        (await registrarAccionCorrectiva({ idReporte: 4_000_000_000, idOperador, descripcion: "x" })).resultado,
      ).toBe("no_encontrado");
    });

    it("sin descripción lanza un error sin tocar la BD", async () => {
      const idReporte = await reporteEnEstado(2);
      await expect(registrarAccionCorrectiva({ idReporte, idOperador, descripcion: "   " })).rejects.toThrow(/descripción/);
      expect(await prisma.historial.count({ where: { idReporte, tipoHistorial: "accion_correctiva" } })).toBe(0);
    });
  });
});
