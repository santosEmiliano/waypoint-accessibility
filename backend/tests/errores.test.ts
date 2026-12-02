import express from 'express';
import request from 'supertest';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { manejarErrores, rutaNoEncontrada } from '../src/errores';

// Nunca debe llegar al cliente
const DETALLE = 'SELECT id_usuario FROM usuarios en C:/servidor/src/db/usuarios.ts';

// Rutas que fallan a propósito, con el mismo 404 y manejador que app.ts
function crearApp() {
  const app = express();
  app.get('/falla', () => {
    throw new Error(DETALLE);
  });
  app.get('/falla-async', async () => {
    throw new Error(DETALLE);
  });
  // Error del cliente no contemplado
  app.get('/peticion-rara', () => {
    throw Object.assign(new Error('request size did not match content length'), {
      status: 400,
      expose: true,
      type: 'request.size.invalid',
    });
  });
  // 4xx sin `expose`: cuenta como error del servidor
  app.get('/status-sin-expose', () => {
    throw Object.assign(new Error(DETALLE), { status: 404 });
  });
  app.use(rutaNoEncontrada);
  app.use(manejarErrores);
  return app;
}

let errores: ReturnType<typeof vi.spyOn>;
let avisos: ReturnType<typeof vi.spyOn>;

beforeEach(() => {
  errores = vi.spyOn(console, 'error').mockImplementation(() => {});
  avisos = vi.spyOn(console, 'warn').mockImplementation(() => {});
});

afterEach(() => {
  vi.restoreAllMocks();
});

const ERROR_INTERNO = { error: { codigo: 'ERROR_INTERNO', mensaje: 'Ocurrió un error en el servidor' } };

describe('un error forzado en una ruta', () => {
  it.each(['/falla', '/falla-async'])('%s responde 500 con JSON limpio, sin el detalle ni la traza', async (ruta) => {
    const res = await request(crearApp()).get(ruta);

    expect(res.status).toBe(500);
    expect(res.headers['content-type']).toContain('application/json');
    expect(res.body).toEqual(ERROR_INTERNO);
    expect(res.text).not.toContain('SELECT');
    expect(res.text).not.toContain('usuarios.ts');
  });

  it('deja el error completo en el log del servidor', async () => {
    await request(crearApp()).get('/falla');

    expect(errores).toHaveBeenCalledOnce();
    expect(String(errores.mock.calls[0]?.[0])).toContain(DETALLE);
  });

  it('un status 4xx sin expose se trata como error del servidor', async () => {
    const res = await request(crearApp()).get('/status-sin-expose');

    expect(res.status).toBe(500);
    expect(res.body).toEqual(ERROR_INTERNO);
  });
});

describe('un error de la petición que no contemplamos', () => {
  it('responde 400 VALIDACION con el mensaje genérico', async () => {
    const res = await request(crearApp()).get('/peticion-rara');

    expect(res.status).toBe(400);
    expect(res.body).toEqual({ error: { codigo: 'VALIDACION', mensaje: 'No se pudo leer la petición', campos: {} } });
  });

  it('deja una sola línea de aviso en el log, no un error', async () => {
    await request(crearApp()).get('/peticion-rara');

    expect(avisos).toHaveBeenCalledOnce();
    expect(avisos.mock.calls[0]?.[0]).toBe(
      'Petición rechazada (400): request.size.invalid - request size did not match content length',
    );
    expect(errores).not.toHaveBeenCalled();
  });
});

describe('una ruta que no existe', () => {
  it('responde 404 RUTA_NO_ENCONTRADA', async () => {
    const res = await request(crearApp()).get('/no-existe');

    expect(res.status).toBe(404);
    expect(res.body).toEqual({ error: { codigo: 'RUTA_NO_ENCONTRADA', mensaje: 'La ruta no existe' } });
  });
});
