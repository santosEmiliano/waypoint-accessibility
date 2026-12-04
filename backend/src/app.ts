import express from 'express';
import cors from 'cors';
import { enviarError, manejarErrores, rutaNoEncontrada } from './errores';
import { CARPETA_UPLOADS } from './middlewares/subida';
import { sanitizar } from './middlewares/sanitizacion';
import {rutasAuth} from './routes/auth'
import { rutasCatalogos } from './routes/catalogos';
import { rutasReportes } from './routes/reportes';
import { rutasEvidencias } from './routes/evidencias';

const app = express();

// Express manda "X-Powered-By: Express" en cada respuesta, Se quito para que no se sepa en que esta hecho el servidor. (Esto lo hago más que nada para practicar seguridad)
app.disable('x-powered-by');

// Se usa nosniff para que el navegador use el Content-Type que mandamos y no adivine el tipo por el contenido. 
// Asi una foto de /uploads nunca se interpreta como HTML o script, aunque alguien meta codigo dentro.
app.use((req, res, next) => {
  res.set('X-Content-Type-Options', 'nosniff');
  next();
});

// Sin CORS_ORIGIN no se permite ningún origen web, varios se separan con comas.
app.use(
  cors({
    origin: process.env.CORS_ORIGIN
      ? process.env.CORS_ORIGIN.split(',').map((origen) => origen.trim())
      : false,
    // El navegador solo deja leer Retry-After si se expone; sin esto la web no sabe cuánto esperar tras un 429
    exposedHeaders: ['Retry-After'],
  }),
);
app.use(express.json({ limit: '20kb' }));
// Limpia el texto del cuerpo antes de que llegue a las rutas
app.use(sanitizar);

app.get('/health', (req, res) => {
  res.json({ estado: 'ok' });
});

// Las fotos son publicas y tienen un UUID para que solo las reciban quienes pueden ver el reporte.
// Como el nombre no se repite, el telefono puede guardarlas en cache sin volver a pedirlas.
app.use('/uploads', express.static(CARPETA_UPLOADS, { index: false, immutable: true, maxAge: '30d' }));
app.use('/uploads', (req, res) => {enviarError(res, 404, 'NO_ENCONTRADO', 'La imagen no existe');});

//API'S
app.use('/auth', rutasAuth);
app.use(rutasCatalogos);
app.use('/reportes', rutasReportes);
app.use('/reportes', rutasEvidencias);

// Siempre al final, después de las rutas
app.use(rutaNoEncontrada);
app.use(manejarErrores);

export default app;
