// Usuarios contra la BD REAL: tests/usuarios.test.ts usa un Prisma falso, así que aquí se comprueba
// que los códigos de error que esperan las funciones (P2002, P2025) son los que de verdad manda la BD,
// el correo único sin importar mayúsculas y dos registros a la vez con el mismo correo.
// Si la BD no está disponible se salta sola, igual que las demás pruebas de integración.
import { afterAll, describe, expect, it } from "vitest";
import { prisma } from "../src/db/prisma";
import {
  actualizarUsuario,
  buscarUsuarioPorCorreo,
  buscarUsuarioPorId,
  CorreoDuplicadoError,
  crearUsuario,
} from "../src/db/usuarios";

async function hayBd(): Promise<boolean> {
  try {
    await prisma.$queryRaw`SELECT 1`;
    return (await prisma.rol.count({ where: { nombreRol: "usuario" } })) === 1;
  } catch {
    return false;
  }
}

const disponible = await hayBd();
const marca = `prueba-usuarios-revision-${Date.now()}`;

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
const USUARIO_INEXISTENTE = 4_000_000_000;
// Un hash cualquiera: estas funciones no lo calculan ni lo revisan
const HASH = "$2b$12$hash-de-prueba-que-no-es-real";

const correo = (sufijo: string) => `${marca}-${sufijo}@prueba.test`;

describe.skipIf(!disponible)("usuarios: revision (BD real)", () => {
  // No hay nada que preparar: cada prueba crea su cuenta con un correo propio
  afterAll(async () => {
    await limpiarPorCorreo(marca);
    await prisma.$disconnect();
  });

  it("crea la cuenta con rol usuario y el correo normalizado, y no devuelve el hash", async () => {
    const creado = await crearUsuario({ nombre: "  Ana  ", correo: `  ${correo("ana").toUpperCase()}  `, contrasenaHash: HASH });
    expect(creado).toMatchObject({ nombreUsuario: "Ana", correoUsuario: correo("ana"), rol: { nombreRol: "usuario" } });
    expect(creado).not.toHaveProperty("contrasenaUsuario");

    // El login la encuentra aunque escriba el correo con otras mayúsculas, y es el único que trae el hash
    const login = await buscarUsuarioPorCorreo(correo("ana").toUpperCase());
    expect(login).toMatchObject({ idUsuario: creado.idUsuario, contrasenaUsuario: HASH });
    expect(await buscarUsuarioPorId(creado.idUsuario)).not.toHaveProperty("contrasenaUsuario");
  });

  it("un correo repetido con otras mayusculas lanza CorreoDuplicadoError (el P2002 real de la BD)", async () => {
    await crearUsuario({ nombre: "Beto", correo: correo("beto"), contrasenaHash: HASH });
    await expect(crearUsuario({ nombre: "Otro", correo: correo("BETO"), contrasenaHash: HASH })).rejects.toBeInstanceOf(CorreoDuplicadoError);
    expect(await prisma.usuario.count({ where: { correoUsuario: correo("beto") } })).toBe(1);
  });

  it("dos registros a la vez con el mismo correo: uno entra y el otro recibe CorreoDuplicadoError", async () => {
    const resultados = await Promise.allSettled([
      crearUsuario({ nombre: "Ceci 1", correo: correo("ceci"), contrasenaHash: HASH }),
      crearUsuario({ nombre: "Ceci 2", correo: correo("CECI"), contrasenaHash: HASH }),
    ]);
    expect(resultados.filter((resultado) => resultado.status === "fulfilled")).toHaveLength(1);
    const rechazo = resultados.find((resultado) => resultado.status === "rejected") as PromiseRejectedResult;
    expect(rechazo.reason).toBeInstanceOf(CorreoDuplicadoError);
    expect(await prisma.usuario.count({ where: { correoUsuario: correo("ceci") } })).toBe(1);
  });

  it("actualizarUsuario con un id que no existe devuelve null (el P2025 real de la BD)", async () => {
    expect(await actualizarUsuario(USUARIO_INEXISTENTE, { nombre: "Nadie" })).toBeNull();
    expect(await actualizarUsuario(USUARIO_INEXISTENTE, {})).toBeNull();
  });

  it("actualizarUsuario cambia el nombre y el hash, y no toca el correo ni el rol", async () => {
    const creado = await crearUsuario({ nombre: "Dani", correo: correo("dani"), contrasenaHash: HASH });
    const actualizado = await actualizarUsuario(creado.idUsuario, { nombre: "  Daniela  ", contrasenaHash: "$2b$12$otro-hash" });
    expect(actualizado).toMatchObject({ nombreUsuario: "Daniela", correoUsuario: correo("dani"), rol: creado.rol });
    expect(actualizado).not.toHaveProperty("contrasenaUsuario");
    const fila = await prisma.usuario.findUniqueOrThrow({ where: { idUsuario: creado.idUsuario } });
    expect(fila).toMatchObject({ contrasenaUsuario: "$2b$12$otro-hash", correoUsuario: correo("dani"), idRol: creado.rol.idRol });
  });

  it("un nombre de 100 emojis cabe completo en la columna", async () => {
    const nombre = "😡".repeat(100);
    const creado = await crearUsuario({ nombre, correo: correo("emoji"), contrasenaHash: HASH });
    expect(creado.nombreUsuario).toBe(nombre);
  });
});
