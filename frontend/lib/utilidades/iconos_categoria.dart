import 'package:flutter/material.dart';

import '../modelos/categoria.dart';

/// El ícono de cada categoría. Se busca por nombre porque los id dependen de
/// la semilla de la BD. Una categoría nueva usa el ícono "Otro".
IconData iconoDeCategoria(Categoria categoria) {
  return switch (categoria.nombre) {
    'Rampas y accesos' => Icons.accessible_forward,
    'Elevadores' => Icons.elevator_outlined,
    'Rutas y banquetas' => Icons.add_road,
    'Señalización' => Icons.signpost_outlined,
    'Baños' => Icons.wc,
    'Mobiliario' => Icons.chair_outlined,
    'Iluminación' => Icons.lightbulb_outline,
    _ => Icons.more_horiz,
  };
}
