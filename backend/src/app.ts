import express from 'express';
import cors from 'cors';
import { manejarErrores, rutaNoEncontrada } from './errores';
import { sanitizar } from './middlewares/sanitizacion';
import {rutasAuth} from './routes/auth'
import { rutasCatalogos } from './routes/catalogos';
import { rutasReportes } from './routes/reportes';
import { rutasEvidencias } from './routes/evidencias';

const app = express();

// Express manda "X-Powered-By: Express" en cada respuesta, Se quito para que no se sepa en que esta hecho el servidor. (Esto lo hago más que nada para practicar seguridad)
app.disable('x-powered-by');

// Sin CORS_ORIGIN no se permite ningún origen web, varios se separan con comas.
// trim quita el espacio después de cada coma, con él, el origen ya no coincide y el navegador bloquea sin avisar.
app.use(
  cors({
    origin: process.env.CORS_ORIGIN
      ? process.env.CORS_ORIGIN.split(',').map((origen) => origen.trim())
      : false,
  }),
);
app.use(express.json({ limit: '20kb' }));
// Limpia el texto del cuerpo antes de que llegue a las rutas
app.use(sanitizar);

app.get('/health', (req, res) => {
  res.json({ estado: 'ok' });
});

//API'S
app.use('/auth', rutasAuth);
app.use(rutasCatalogos);
app.use('/reportes', rutasReportes);
app.use('/reportes', rutasEvidencias);

// Siempre al final, después de las rutas
app.use(rutaNoEncontrada);
app.use(manejarErrores);

export default app;
