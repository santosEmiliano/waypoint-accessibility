// ==========================================  CONTROLADOR CATALOGOS ==========================================

//----------- IMPORTACIONES -----------
import type { Request, Response } from "express";
import { listarCategorias } from "../db/categorias";

// ----------- FUNCIONES -----------

// GET /categorias. El contrato las pide por id: Así salen en el orden de la semilla
export async function obtenerCategorias(req: Request, res: Response) {
  const categorias = [...(await listarCategorias())].sort((a, b) => a.idCategoria - b.idCategoria);
  res.json({
    categorias: categorias.map((c) => ({
      id_categoria: c.idCategoria,
      nombre_categoria: c.nombreCategoria,
    })),
  });
}
