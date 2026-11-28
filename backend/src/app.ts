import express, { type NextFunction, type Request, type Response } from 'express';
import cors from 'cors';
import { sanitizar } from './middlewares/sanitizacion';

const app = express();

// Express manda "X-Powered-By: Express" en cada respuesta; Se quito para que no se sepa en que esta hecho el servidor. (Esto lo hago más que nada para practicar seguridad)
app.disable('x-powered-by');

// body-parser agrega `type` a sus errores, por ejemplo entity.parse.failed o entity.too.large.
// Express y body-parser marcan con `status` 4xx y `expose` los errores que causó la petición, no el servidor.
// zlib agrega `code` cuando el cuerpo comprimido viene dañado (Z_DATA_ERROR).
type ErrorDeExpress = Error & { type?: string; status?: number; expose?: boolean; code?: string };

// Mensaje claro para los errores de la petición que ya conocemos
const MENSAJES_PETICION: Record<string, string> = {
  'charset.unsupported': 'El cuerpo debe estar en UTF-8',
  'encoding.unsupported': 'La compresión del cuerpo no es compatible',
  Z_DATA_ERROR: 'El cuerpo comprimido está dañado',
};

// Sin CORS_ORIGIN no se permite ningún origen web; varios se separan con comas.
// trim quita el espacio después de cada coma; con él, el origen ya no coincide y el navegador bloquea sin avisar.
app.use(
  cors({
    origin: process.env.CORS_ORIGIN
      ? process.env.CORS_ORIGIN.split(',').map((origen) => origen.trim())
      : false,
  }),
);
app.use(express.json({ limit: '20kb' }));
// Limpia el texto del cuerpo antes de que llegue a las rutas (#35)
app.use(sanitizar);

app.get('/health', (req, res) => {
  res.json({ estado: 'ok' });
});

app.use((req, res) => {
  res.status(404).json({ error: { codigo: 'RUTA_NO_ENCONTRADA', mensaje: 'La ruta no existe' } });
});

// Express lo reconoce como manejador de errores por tener cuatro parámetros
app.use((error: ErrorDeExpress, req: Request, res: Response, next: NextFunction) => {
  // Si la respuesta ya se empezó a enviar no se puede mandar otro JSON; Express cierra la conexión
  if (res.headersSent) {
    return next(error);
  }
  if (error.type === 'entity.parse.failed') {
    return res.status(400).json({ error: { codigo: 'VALIDACION', mensaje: 'El cuerpo no es un JSON válido' } });
  }
  if (error.type === 'entity.too.large') {
    return res.status(400).json({ error: { codigo: 'VALIDACION', mensaje: 'El cuerpo de la petición es demasiado grande' } });
  }
  // Otros errores de la petición: es culpa del cliente, así que no es un 500
  if (error.expose && error.status && error.status >= 400 && error.status < 500) {
    const conocido = MENSAJES_PETICION[error.type ?? error.code ?? ''];
    if (conocido) {
      return res.status(400).json({ error: { codigo: 'VALIDACION', mensaje: conocido } });
    }
    // Uno que no contemplamos: una sola línea, sin la traza, para saber que pasó sin llenar el log
    console.warn(`Petición rechazada (${error.status}): ${error.type ?? error.code ?? 'sin tipo'} - ${error.message}`);
    return res.status(400).json({ error: { codigo: 'VALIDACION', mensaje: 'No se pudo leer la petición' } });
  }
  console.error(error);
  res.status(500).json({ error: { codigo: 'ERROR_INTERNO', mensaje: 'Ocurrió un error en el servidor' } });
});

export default app;
