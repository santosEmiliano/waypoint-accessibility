// ==========================================  CONTROLADOR CATALOGOS ==========================================

//----------- IMPORTACIONES -----------
import type { Request, Response } from "express";
import { listarCategorias, listarEstados } from "../db/categorias";

// ----------- FUNCIONES -----------

// GET /categorias. El contrato las pide por id: Asi salen en el orden de la semilla
export async function obtenerCategorias(req: Request, res: Response) {
  const categorias = [...(await listarCategorias())].sort((a, b) => a.idCategoria - b.idCategoria);
  res.json({
    categorias: categorias.map((c) => ({
      id_categoria: c.idCategoria,
      nombre_categoria: c.nombreCategoria,
    })),
  });
}

// GET /estados. listarEstados ya los da por orden_estado.
export async function obtenerEstados(req: Request, res: Response) {
  const estados = await listarEstados();
  res.json({
    estados: estados.map((e) => ({
      id_estado: e.idEstado,
      nombre_estado: e.nombreEstado,
      orden_estado: e.ordenEstado,
    })),
  });
}
