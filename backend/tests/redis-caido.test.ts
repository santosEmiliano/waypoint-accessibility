// Con el cliente real de Redis apuntando a un puerto donde no hay nada escuchando.
// Antes, connect() reintentaba para siempre y cada petición protegida se quedaba colgada.
// No necesita Redis levantado.
import { afterAll, describe, expect, it } from "vitest";

process.env.REDIS_URL = "redis://default:x@127.0.0.1:1";
const { obtenerRedis, cerrarRedis, ESPERA_CONEXION_MS } = await import("../src/redis");

afterAll(async () => {
  await cerrarRedis();
});

describe("si Redis no responde", () => {
  it("obtenerRedis falla en unos segundos en vez de quedarse esperando", async () => {
    const inicio = performance.now();
    await expect(obtenerRedis()).rejects.toThrow();
    expect(performance.now() - inicio).toBeLessThan(ESPERA_CONEXION_MS + 1000);
  });

  it("la siguiente petición lo vuelve a intentar y también falla rápido", async () => {
    const inicio = performance.now();
    await expect(obtenerRedis()).rejects.toThrow();
    expect(performance.now() - inicio).toBeLessThan(ESPERA_CONEXION_MS + 1000);
  });
});
