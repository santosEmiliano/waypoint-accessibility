// Revisión de reportes contra la BD REAL: concurrencia de verdad (dos transacciones a la vez),
// reportes cancelados y Resueltos, el ciclo completo de estados, la fecha de actualización, casos
// borde de paginación y búsqueda, y que los límites de la validación quepan en las columnas.
// Cada prueba crea sus propios reportes con su propio usuario y al final se borra todo lo creado.
// Si la BD no está disponible se salta sola, igual que las demás pruebas de integración.
import { afterAll, beforeAll, describe, expect, it } from "vitest";
import { consultarHistorial } from "../src/db/historial";
import { prisma } from "../src/db/prisma";
import {
  asignarReporte,
  cambiarEstadoReporte,
  cancelarReporte,
  contarReportesPorEstado,
  crearReporte,
  listarReportes,
  obtenerReporte,
  type FiltrosReportes,
  type OrdenReportes,
} from "../src/db/reportes";

async function hayBd(): Promise<boolean> {
  try {
    await prisma.$queryRaw`SELECT 1`;
    return (await prisma.estado.count()) === 4 && (await prisma.categoria.count()) >= 1;
  } catch {
    return false;
  }
}

const disponible = await hayBd();
const marca = `prueba-reportes-revision-${Date.now()}`;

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
// Un id de usuario que no existe: la llave foránea lo rechaza
const USUARIO_INEXISTENTE = 4_000_000_000;
const ESTADO_INEXISTENTE = 250;
const FECHA_VIEJA = new Date("2020-01-01T00:00:00Z");

describe.skipIf(!disponible)("reportes: revision (BD real)", () => {
  let idUsuario: number;
  let idOperadorA: number;
  let idOperadorB: number;
  let idCategoria: number;
  // Por orden: Reportado, En análisis, En atención, Resuelto
  let estados: number[];

  const nuevoReporte = (titulo = marca) => crearReporte({ idUsuario, titulo, descripcion: "d", idCategoria, ubicacion: "u" });
  const leer = (idReporte: number) => prisma.reporte.findUniqueOrThrow({ where: { idReporte } });
  const tiposHistorial = async (idReporte: number) =>
    (await prisma.historial.findMany({ where: { idReporte }, orderBy: { idHistorial: "asc" } })).map((fila) => fila.tipoHistorial);
  const avanzar = (idReporte: number, desde: number, quien = idOperadorA) =>
    cambiarEstadoReporte({ idReporte, idUsuario: quien, idEstadoActual: estados[desde], idEstadoNuevo: estados[desde + 1] });

  // Pide todas las páginas hasta que una sale incompleta
  async function todasLasPaginas(filtros: FiltrosReportes, limite: number, orden?: OrdenReportes) {
    const paginas: number[][] = [];
    for (let desde = 0; ; desde += limite) {
      const pagina = await listarReportes(filtros, { limite, desde, orden });
      paginas.push(pagina.map((reporte) => reporte.idReporte));
      if (pagina.length < limite) return paginas;
    }
  }

  beforeAll(async () => {
    const [rolUsuario, rolOperador] = await Promise.all([
      prisma.rol.findUniqueOrThrow({ where: { nombreRol: "usuario" } }),
      prisma.rol.findUniqueOrThrow({ where: { nombreRol: "operador" } }),
    ]);
    const crear = (nombre: string, sufijo: string, idRol: number) =>
      prisma.usuario.create({ data: { nombreUsuario: nombre, correoUsuario: `${marca}-${sufijo}@prueba.test`, contrasenaUsuario: "x", idRol } });
    idUsuario = (await crear("Creador", "c", rolUsuario.idRol)).idUsuario;
    idOperadorA = (await crear("Operador A", "a", rolOperador.idRol)).idUsuario;
    idOperadorB = (await crear("Operador B", "b", rolOperador.idRol)).idUsuario;
    idCategoria = (await prisma.categoria.findFirstOrThrow()).idCategoria;
    estados = (await prisma.estado.findMany({ orderBy: { ordenEstado: "asc" } })).map((estado) => estado.idEstado);
  });

  afterAll(async () => {
    await limpiarPorCorreo(marca);
    await prisma.$disconnect();
  });

  describe("concurrencia (dos transacciones a la vez)", () => {
    it("dos cambios de estado iguales a la vez (doble clic): solo uno avanza y queda un solo cambio_estado", async () => {
      const { idReporte } = await nuevoReporte();
      const [a, b] = await Promise.all([avanzar(idReporte, 0), avanzar(idReporte, 0)]);
      expect([a.actualizadas, b.actualizadas].sort()).toEqual([0, 1]);
      expect((await leer(idReporte)).idEstado).toBe(estados[1]);
      expect(await tiposHistorial(idReporte)).toEqual(["creacion", "cambio_estado"]);
    });

    it("cancelar y cambiar de estado a la vez: gana exactamente uno y nunca queda cancelado fuera de Reportado", async () => {
      for (let vuelta = 0; vuelta < 8; vuelta++) {
        const { idReporte } = await nuevoReporte();
        const [cancelacion, cambio] = await Promise.all([cancelarReporte({ idReporte, idUsuario }), avanzar(idReporte, 0)]);
        const ganoCancelar = cancelacion.resultado === "ok";
        const ganoCambio = cambio.actualizadas === 1;
        expect(ganoCancelar !== ganoCambio).toBe(true);

        const final = await leer(idReporte);
        if (ganoCancelar) {
          expect(final).toMatchObject({ canceladoReporte: true, idEstado: estados[0] });
          expect(await tiposHistorial(idReporte)).toEqual(["creacion", "cancelacion"]);
        } else {
          expect(cancelacion.resultado).toBe("no_editable");
          expect(final).toMatchObject({ canceladoReporte: false, idEstado: estados[1] });
          expect(await tiposHistorial(idReporte)).toEqual(["creacion", "cambio_estado"]);
        }
      }
    });

    it("dos operadores distintos a la vez: el que gana queda como operador y es el mismo del historial", async () => {
      for (let vuelta = 0; vuelta < 3; vuelta++) {
        const { idReporte } = await nuevoReporte();
        const [a, b] = await Promise.all([
          asignarReporte({ idReporte, idOperador: idOperadorA }),
          asignarReporte({ idReporte, idOperador: idOperadorB }),
        ]);
        expect([a.actualizadas, b.actualizadas].sort()).toEqual([0, 1]);
        const ganador = a.actualizadas === 1 ? idOperadorA : idOperadorB;
        expect((a.actualizadas === 1 ? a : b).reporte?.operador?.idUsuario).toBe(ganador);
        expect((await leer(idReporte)).idOperador).toBe(ganador);
        const asignaciones = await prisma.historial.findMany({ where: { idReporte, tipoHistorial: "asignacion" } });
        expect(asignaciones.map((fila) => fila.idUsuario)).toEqual([ganador]);
      }
    });
  });

  describe("reportes cancelados, asignados y Resueltos", () => {
    it("un reporte ya asignado no se reasigna a otro operador", async () => {
      const { idReporte } = await nuevoReporte();
      expect((await asignarReporte({ idReporte, idOperador: idOperadorA })).actualizadas).toBe(1);
      expect(await asignarReporte({ idReporte, idOperador: idOperadorB })).toEqual({ actualizadas: 0, reporte: null });
      expect((await leer(idReporte)).idOperador).toBe(idOperadorA);
      expect(await tiposHistorial(idReporte)).toEqual(["creacion", "asignacion"]);
    });

    it("un reporte cancelado no se asigna ni cambia de estado, y no se escribe historial", async () => {
      const { idReporte } = await nuevoReporte();
      expect((await cancelarReporte({ idReporte, idUsuario })).resultado).toBe("ok");

      expect(await asignarReporte({ idReporte, idOperador: idOperadorA })).toEqual({ actualizadas: 0, reporte: null });
      expect(await avanzar(idReporte, 0)).toEqual({ actualizadas: 0, reporte: null });
      expect(await leer(idReporte)).toMatchObject({ idOperador: null, idEstado: estados[0], canceladoReporte: true });
      expect(await tiposHistorial(idReporte)).toEqual(["creacion", "cancelacion"]);
    });

    it("un reporte cancelado se consulta igual, solo sale con cancelados: true y deja de contar en el resumen", async () => {
      const { idReporte } = await nuevoReporte();
      const antes = await contarReportesPorEstado({ idUsuario });
      await cancelarReporte({ idReporte, idUsuario, razon: "Ya lo repararon" });
      const despues = await contarReportesPorEstado({ idUsuario });

      expect(await obtenerReporte(idReporte, { idUsuario })).toMatchObject({
        canceladoReporte: true,
        razonCancelacionReporte: "Ya lo repararon",
      });
      expect((await listarReportes({ idUsuario })).map((r) => r.idReporte)).not.toContain(idReporte);
      expect((await listarReportes({ idUsuario, cancelados: true })).map((r) => r.idReporte)).toContain(idReporte);
      expect(despues[0].total).toBe(antes[0].total - 1);
      // El historial de un cancelado se sigue viendo, con la cancelación al final
      expect((await consultarHistorial(idReporte, { idUsuario }))?.map((fila) => fila.tipoHistorial)).toEqual(["creacion", "cancelacion"]);
    });

    it("ciclo completo de Reportado a Resuelto: un paso a la vez, con el historial en orden", async () => {
      const { idReporte } = await nuevoReporte();
      await asignarReporte({ idReporte, idOperador: idOperadorA });
      for (let paso = 0; paso < 3; paso++) {
        const resultado = await avanzar(idReporte, paso);
        expect(resultado.actualizadas).toBe(1);
        expect(resultado.reporte?.estado.ordenEstado).toBe(paso + 2);
      }

      const linea = await consultarHistorial(idReporte, { idUsuario });
      expect(linea?.map((fila) => fila.tipoHistorial)).toEqual(["creacion", "asignacion", "cambio_estado", "cambio_estado", "cambio_estado"]);
      expect(linea?.slice(2).map((fila) => [fila.estadoAnterior?.ordenEstado, fila.estadoNuevo?.ordenEstado])).toEqual([
        [1, 2],
        [2, 3],
        [3, 4],
      ]);
      // Ya Resuelto, el dueño no lo puede cancelar
      expect((await cancelarReporte({ idReporte, idUsuario })).resultado).toBe("no_editable");
    });

    it("un reporte Resuelto sin operador tampoco se puede tomar", async () => {
      const { idReporte } = await nuevoReporte();
      for (let paso = 0; paso < 3; paso++) await avanzar(idReporte, paso);
      expect(await asignarReporte({ idReporte, idOperador: idOperadorB })).toEqual({ actualizadas: 0, reporte: null });
      expect((await leer(idReporte)).idOperador).toBeNull();
    });
  });

  describe("transacciones: si algo falla no queda nada a medias", () => {
    it("asignar con un operador que no existe falla y el reporte sigue sin operador ni historial nuevo", async () => {
      const { idReporte } = await nuevoReporte();
      await expect(asignarReporte({ idReporte, idOperador: USUARIO_INEXISTENTE })).rejects.toThrow();
      expect((await leer(idReporte)).idOperador).toBeNull();
      expect(await tiposHistorial(idReporte)).toEqual(["creacion"]);
    });

    it("cambiar a un estado que no existe falla y el reporte sigue igual", async () => {
      const { idReporte } = await nuevoReporte();
      await expect(
        cambiarEstadoReporte({ idReporte, idUsuario: idOperadorA, idEstadoActual: estados[0], idEstadoNuevo: ESTADO_INEXISTENTE }),
      ).rejects.toThrow();
      expect((await leer(idReporte)).idEstado).toBe(estados[0]);
      expect(await tiposHistorial(idReporte)).toEqual(["creacion"]);
    });

    it("cambiar al mismo estado lo rechaza la BD (chk_historial_estados) y no deja historial", async () => {
      // La API responde 409 antes de llegar aquí; si llegara, la BD no deja un cambio_estado sin cambio
      const { idReporte } = await nuevoReporte();
      await expect(
        cambiarEstadoReporte({ idReporte, idUsuario: idOperadorA, idEstadoActual: estados[0], idEstadoNuevo: estados[0] }),
      ).rejects.toThrow("chk_historial_estados");
      expect(await tiposHistorial(idReporte)).toEqual(["creacion"]);
    });

    it("cancelar recorta la razon, y una razon de puros espacios queda en null", async () => {
      const conRazon = await nuevoReporte();
      await cancelarReporte({ idReporte: conRazon.idReporte, idUsuario, razon: "  Ya no aplica  " });
      expect((await leer(conRazon.idReporte)).razonCancelacionReporte).toBe("Ya no aplica");

      const sinRazon = await nuevoReporte();
      await cancelarReporte({ idReporte: sinRazon.idReporte, idUsuario, razon: "   " });
      expect((await leer(sinRazon.idReporte)).razonCancelacionReporte).toBeNull();
    });
  });

  describe("fecha de actualizacion", () => {
    it("cambiar de estado, asignar y cancelar actualizan la fecha de actualizacion", async () => {
      const cambiaEstado = await nuevoReporte();
      const seAsigna = await nuevoReporte();
      const seCancela = await nuevoReporte();
      await prisma.reporte.updateMany({
        where: { idReporte: { in: [cambiaEstado.idReporte, seAsigna.idReporte, seCancela.idReporte] } },
        data: { actualizacionReporte: FECHA_VIEJA },
      });

      await avanzar(cambiaEstado.idReporte, 0);
      await asignarReporte({ idReporte: seAsigna.idReporte, idOperador: idOperadorA });
      await cancelarReporte({ idReporte: seCancela.idReporte, idUsuario });

      for (const { idReporte } of [cambiaEstado, seAsigna, seCancela]) {
        expect((await leer(idReporte)).actualizacionReporte.getTime()).toBeGreaterThan(FECHA_VIEJA.getTime());
      }
    });

    it("por actualizacion: con la misma fecha desempata por id, y el que cambia de estado sube al primer lugar", async () => {
      const titulo = `${marca}-orden`;
      const [x, y, z] = [await nuevoReporte(titulo), await nuevoReporte(titulo), await nuevoReporte(titulo)];
      await prisma.reporte.updateMany({
        where: { idReporte: { in: [x.idReporte, y.idReporte, z.idReporte] } },
        data: { actualizacionReporte: FECHA_VIEJA },
      });
      const filtros = { idUsuario, texto: titulo };

      expect((await listarReportes(filtros, { orden: "actualizacion" })).map((r) => r.idReporte)).toEqual([z.idReporte, y.idReporte, x.idReporte]);
      await avanzar(x.idReporte, 0);
      expect((await listarReportes(filtros, { orden: "actualizacion" })).map((r) => r.idReporte)).toEqual([x.idReporte, z.idReporte, y.idReporte]);
      // Por creación el orden no cambia
      expect((await listarReportes(filtros)).map((r) => r.idReporte)).toEqual([z.idReporte, y.idReporte, x.idReporte]);
    });
  });

  describe("paginacion y busqueda", () => {
    it("desde mas alla del total, y desde el maximo de INT UNSIGNED, devuelven una lista vacia", async () => {
      await nuevoReporte();
      expect(await listarReportes({ idUsuario }, { limite: 5, desde: 10_000 })).toEqual([]);
      expect(await listarReportes({ idUsuario }, { desde: 4_294_967_295 })).toEqual([]);
    });

    it("los cancelados tambien se paginan, sin repetir ni saltar", async () => {
      for (let i = 0; i < 3; i++) {
        const { idReporte } = await nuevoReporte();
        await cancelarReporte({ idReporte, idUsuario });
      }
      const completa = (await listarReportes({ idUsuario, cancelados: true })).map((r) => r.idReporte);
      expect(completa.length).toBeGreaterThanOrEqual(3);
      expect((await todasLasPaginas({ idUsuario, cancelados: true }, 2)).flat()).toEqual(completa);
    });

    it("por actualizacion tambien se pagina sin repetir ni saltar aunque todas las fechas empaten", async () => {
      const titulo = `${marca}-empate`;
      const ids: number[] = [];
      for (let i = 0; i < 5; i++) ids.push((await nuevoReporte(titulo)).idReporte);
      await prisma.reporte.updateMany({ where: { idReporte: { in: ids } }, data: { actualizacionReporte: FECHA_VIEJA } });
      const paginas = await todasLasPaginas({ idUsuario, texto: titulo }, 2, "actualizacion");
      expect(paginas.flat()).toEqual([...ids].reverse());
    });

    it("la busqueda no distingue mayusculas ni acentos", async () => {
      const { idReporte } = await nuevoReporte(`${marca} Escalón roto`);
      const encontrados = await listarReportes({ idUsuario, texto: `${marca} ESCALON`.toUpperCase() });
      expect(encontrados.map((r) => r.idReporte)).toEqual([idReporte]);
    });

    it("una diagonal invertida seguida de % se busca literal", async () => {
      const conDiagonal = await nuevoReporte(`${marca} 50\\% libre`);
      await nuevoReporte(`${marca} 50% libre`);
      const encontrados = await listarReportes({ idUsuario, texto: "\\%" });
      expect(encontrados.map((r) => r.idReporte)).toEqual([conDiagonal.idReporte]);
    });
  });

  describe("los limites de la validacion caben en las columnas", () => {
    it("un titulo de 200 emojis, una ubicacion de 255 y una descripcion de 2000 se guardan completos", async () => {
      const datos = { titulo: "😡".repeat(200), descripcion: "😡".repeat(2000), ubicacion: "♿".repeat(255) };
      const { idReporte } = await crearReporte({ idUsuario, idCategoria, ...datos });
      expect(await leer(idReporte)).toMatchObject({
        tituloReporte: datos.titulo,
        descripcionReporte: datos.descripcion,
        ubicacionReporte: datos.ubicacion,
      });
    });

    it("las coordenadas con 6 decimales se guardan exactas", async () => {
      const { idReporte } = await crearReporte({
        idUsuario,
        idCategoria,
        titulo: marca,
        descripcion: "d",
        ubicacion: "u",
        latitud: 21.913561,
        longitud: -102.315021,
      });
      const guardado = await leer(idReporte);
      expect(Number(guardado.latitudReporte)).toBe(21.913561);
      expect(Number(guardado.longitudReporte)).toBe(-102.315021);
    });
  });
});
