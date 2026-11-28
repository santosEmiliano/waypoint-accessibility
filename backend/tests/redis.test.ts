// La conexión a Redis se abre una sola vez aunque lleguen varias peticiones a la vez.
// Usa un cliente falso: no necesita Redis levantado.
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";

const { createClient } = vi.hoisted(() => ({ createClient: vi.fn() }));
vi.mock("redis", () => ({ createClient }));

const { obtenerRedis, cerrarRedis } = await import("../src/redis");

// Cliente falso cuya conexión termina cuando la prueba decide
function clienteFalso(conectar: () => Promise<void> = () => Promise.resolve()) {
  return {
    on: vi.fn(),
    connect: vi.fn(conectar),
    quit: vi.fn(() => Promise.resolve()),
    destroy: vi.fn(),
  };
}

type OpcionesCliente = {
  disableOfflineQueue?: boolean;
  socket?: { connectTimeout?: number; reconnectStrategy?: (intentos: number, causa: Error) => unknown };
};

// Las opciones con las que se creó el último cliente
function opcionesUsadas(): OpcionesCliente {
  return createClient.mock.calls.at(-1)?.[0] as OpcionesCliente;
}

// El manejador que el código registró para un evento del cliente falso
function manejador(cliente: ReturnType<typeof clienteFalso>, evento: string): () => void {
  const llamada = cliente.on.mock.calls.find(([nombre]) => nombre === evento);
  if (!llamada) throw new Error(`No se registró el evento ${evento}`);
  return llamada[1] as () => void;
}

beforeEach(() => {
  process.env.REDIS_URL = "redis://127.0.0.1:6379";
  createClient.mockReset();
});

afterEach(async () => {
  await cerrarRedis();
});

describe("obtenerRedis", () => {
  it("dos peticiones a la vez antes de conectar comparten un solo cliente", async () => {
    let terminarConexion!: () => void;
    const cliente = clienteFalso(() => new Promise<void>((resolve) => (terminarConexion = resolve)));
    createClient.mockReturnValue(cliente);

    const primera = obtenerRedis();
    const segunda = obtenerRedis();
    terminarConexion();

    expect(await primera).toBe(cliente);
    expect(await segunda).toBe(cliente);
    expect(createClient).toHaveBeenCalledTimes(1);
    expect(cliente.connect).toHaveBeenCalledTimes(1);
  });

  it("ya conectado, devuelve el mismo cliente", async () => {
    createClient.mockReturnValue(clienteFalso());
    const primero = await obtenerRedis();
    expect(await obtenerRedis()).toBe(primero);
    expect(createClient).toHaveBeenCalledTimes(1);
  });

  it("si la conexión falla, la siguiente petición lo vuelve a intentar", async () => {
    createClient.mockReturnValueOnce(clienteFalso(() => Promise.reject(new Error("ECONNREFUSED"))));
    await expect(obtenerRedis()).rejects.toThrow("ECONNREFUSED");

    const bueno = clienteFalso();
    createClient.mockReturnValueOnce(bueno);
    expect(await obtenerRedis()).toBe(bueno);
    expect(createClient).toHaveBeenCalledTimes(2);
  });

  it("cerrarRedis cierra el cliente y la siguiente petición abre uno nuevo", async () => {
    const primero = clienteFalso();
    createClient.mockReturnValueOnce(primero);
    await obtenerRedis();
    await cerrarRedis();
    expect(primero.quit).toHaveBeenCalledTimes(1);

    const segundo = clienteFalso();
    createClient.mockReturnValueOnce(segundo);
    expect(await obtenerRedis()).toBe(segundo);
  });

  it("si quit falla (Redis caído), cerrarRedis corta la conexión de golpe", async () => {
    const cliente = clienteFalso();
    cliente.quit.mockRejectedValueOnce(new Error("The client is offline"));
    createClient.mockReturnValueOnce(cliente);
    await obtenerRedis();
    await cerrarRedis();
    expect(cliente.destroy).toHaveBeenCalledTimes(1);
  });

  it("si el cliente se cierra por su cuenta, la siguiente petición abre uno nuevo", async () => {
    const primero = clienteFalso();
    createClient.mockReturnValueOnce(primero);
    await obtenerRedis();
    manejador(primero, "end")();

    const segundo = clienteFalso();
    createClient.mockReturnValueOnce(segundo);
    expect(await obtenerRedis()).toBe(segundo);
  });

  it("sin conexión con Redis, los comandos fallan al momento en vez de esperar en cola", async () => {
    createClient.mockReturnValue(clienteFalso());
    await obtenerRedis();
    expect(opcionesUsadas().disableOfflineQueue).toBe(true);
    expect(opcionesUsadas().socket?.connectTimeout).toBeGreaterThan(0);
  });

  it("en la primera conexión se rinde al primer fallo; ya conectado, sigue reintentando", async () => {
    let terminarConexion!: () => void;
    createClient.mockReturnValue(clienteFalso(() => new Promise<void>((resolve) => (terminarConexion = resolve))));
    const pendiente = obtenerRedis();
    const estrategia = opcionesUsadas().socket!.reconnectStrategy!;
    const causa = new Error("ECONNREFUSED");

    // Todavía no conecta: devolver el error hace que connect() falle en vez de esperar para siempre
    expect(estrategia(0, causa)).toBe(causa);

    terminarConexion();
    await pendiente;
    // Ya conectado: espera un poco más en cada intento, hasta 2 s
    expect(estrategia(1, causa)).toBe(100);
    expect(estrategia(50, causa)).toBe(2000);
  });

  it("sin REDIS_URL lanza un error claro", async () => {
    delete process.env.REDIS_URL;
    await expect(obtenerRedis()).rejects.toThrow("Falta REDIS_URL");
    expect(createClient).not.toHaveBeenCalled();
  });
});
