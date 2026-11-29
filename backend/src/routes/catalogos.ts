// --------------   RUTAS CATALOGOS  ----------------------
import { Router } from "express";
import { autenticar } from "../auth/middleware";
import { obtenerCategorias, obtenerEstados } from "../controllers/catalogos";

// Se monta sin prefijo porque cada catálogo tiene su propia ruta (/categorias, /estados)
export const rutasCatalogos = Router();

// Ruta para las categorías del formulario.
rutasCatalogos.get("/categorias", autenticar, obtenerCategorias);

// Ruta para los estados de los reportes, en orden.
rutasCatalogos.get("/estados", autenticar, obtenerEstados);
