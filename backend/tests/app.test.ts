import { describe, it, expect } from 'vitest';
import request from 'supertest';

// CORS_ORIGIN se lee al importar la app, por eso va antes del import.
// El espacio después de la coma es a propósito: comprueba que se recorta.
process.env.CORS_ORIGIN = 'http://localhost:8080, http://localhost:3001';
const { default: app } = await import('../src/app');

describe('GET /health', () => {
  it('responde que el servidor está activo', async () => {
    const res = await request(app).get('/health');

    expect(res.status).toBe(200);
    expect(res.body).toEqual({ estado: 'ok' });
  });

  it('no dice qué servidor responde (sin X-Powered-By)', async () => {
    const res = await request(app).get('/health');

    expect(res.headers['x-powered-by']).toBeUndefined();
  });

  it('manda X-Content-Type-Options: nosniff', async () => {
    const res = await request(app).get('/health');

    expect(res.headers['x-content-type-options']).toBe('nosniff');
  });
});

describe('Errores', () => {
  it('responde 404 RUTA_NO_ENCONTRADA si la ruta no existe', async () => {
    const res = await request(app).get('/no-existe');

    expect(res.status).toBe(404);
    expect(res.body.error.codigo).toBe('RUTA_NO_ENCONTRADA');
    // También en los errores
    expect(res.headers['x-content-type-options']).toBe('nosniff');
  });

  it('responde 400 VALIDACION si el JSON está mal formado', async () => {
    const res = await request(app)
      .post('/health')
      .set('Content-Type', 'application/json')
      .send('{"correo_usuario": "ana@');

    expect(res.status).toBe(400);
    expect(res.body.error.codigo).toBe('VALIDACION');
  });

  it('pasa el cuerpo por la sanitización antes de las rutas: un JSON muy anidado responde 400', async () => {
    const res = await request(app)
      .post('/health')
      .send({ a: { b: { c: { d: { e: { f: 'demasiado hondo' } } } } } });

    expect(res.status).toBe(400);
    expect(res.body.error.codigo).toBe('VALIDACION');
  });

  it('responde 400 VALIDACION si el JSON pasa de 20 KB', async () => {
    const res = await request(app)
      .post('/health')
      .send({ texto: 'a'.repeat(30000) });

    expect(res.status).toBe(400);
    expect(res.body.error.codigo).toBe('VALIDACION');
  });

  // Errores que causa la petición y que antes salían como 500 ERROR_INTERNO
  it.each([
    ['un JSON mal escrito', { 'Content-Type': 'application/json' }, '{"correo": ', 'El cuerpo no es un JSON válido'],
    ['un charset que no es UTF-8', { 'Content-Type': 'application/json; charset=latin1' }, '{"a":1}', 'El cuerpo debe estar en UTF-8'],
    ['un Content-Encoding desconocido', { 'Content-Type': 'application/json', 'Content-Encoding': 'raro' }, '{"a":1}', 'La compresión del cuerpo no es compatible'],
    ['un cuerpo gzip corrupto', { 'Content-Type': 'application/json', 'Content-Encoding': 'gzip' }, 'no es gzip', 'El cuerpo comprimido está dañado'],
  ])('responde 400 VALIDACION con %s, no 500', async (_caso, encabezados, cuerpo, mensaje) => {
    const res = await request(app).post('/health').set(encabezados).send(cuerpo);

    expect(res.status).toBe(400);
    expect(res.body).toEqual({ error: { codigo: 'VALIDACION', mensaje, campos: {} } });
  });
});

describe('CORS', () => {
  it('permite el origen de la versión web', async () => {
    const res = await request(app).get('/health').set('Origin', 'http://localhost:8080');

    expect(res.headers['access-control-allow-origin']).toBe('http://localhost:8080');
  });

  it('permite varios orígenes aunque lleven espacio después de la coma', async () => {
    const res = await request(app).get('/health').set('Origin', 'http://localhost:3001');

    expect(res.headers['access-control-allow-origin']).toBe('http://localhost:3001');
  });

  it('no permite un origen ajeno', async () => {
    const res = await request(app).get('/health').set('Origin', 'https://otro-sitio.com');

    expect(res.headers['access-control-allow-origin']).toBeUndefined();
  });

  it('deja que la web lea Retry-After', async () => {
    const res = await request(app).get('/health').set('Origin', 'http://localhost:8080');

    expect(res.headers['access-control-expose-headers']).toBe('Retry-After');
  });
});
