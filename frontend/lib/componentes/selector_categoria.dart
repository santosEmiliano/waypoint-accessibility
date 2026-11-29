import 'package:flutter/material.dart';

import '../modelos/categoria.dart';
import '../tema/colores_waypoint.dart';
import '../utilidades/iconos_categoria.dart';

/// Las categorías como botones en dos columnas. Solo se puede elegir una, la
/// elegida va rellena del color "tinta" de la paleta de Waypoint.
class SelectorCategoria extends StatelessWidget {
  const SelectorCategoria({
    super.key,
    required this.categorias,
    required this.elegida,
    required this.alElegir,
    this.error,
  });

  final List<Categoria> categorias;
  final int? elegida;
  final ValueChanged<Categoria> alElegir;

  /// Se muestra debajo si se quiso seguir sin elegir.
  final String? error;

  @override
  Widget build(BuildContext context) {
    final c = context.colores;
    final texto = Theme.of(context).textTheme;

    // De dos en dos, cada renglón con la altura del botón más alto.
    final renglones = <Widget>[
      for (var i = 0; i < categorias.length; i += 2)
        Padding(
          padding: EdgeInsets.only(top: i == 0 ? 0 : 12),
          child: IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(child: _opcion(categorias[i])),
                const SizedBox(width: 12),
                Expanded(
                  child: i + 1 < categorias.length
                      ? _opcion(categorias[i + 1])
                      : const SizedBox.shrink(),
                ),
              ],
            ),
          ),
        ),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ...renglones,
        if (error case final mensaje?) ...[
          const SizedBox(height: 10),
          Text(mensaje, style: texto.bodySmall!.copyWith(color: c.aviso)),
        ],
      ],
    );
  }

  Widget _opcion(Categoria categoria) => _Opcion(
    categoria: categoria,
    elegida: categoria.id == elegida,
    alTocar: () => alElegir(categoria),
  );
}

class _Opcion extends StatelessWidget {
  const _Opcion({
    required this.categoria,
    required this.elegida,
    required this.alTocar,
  });

  final Categoria categoria;
  final bool elegida;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    final c = context.colores;
    final texto = Theme.of(context).textTheme;
    final color = elegida ? c.suelo : c.tinta;
    final forma = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(16),
      side: BorderSide(color: elegida ? c.tinta : c.linea, width: 2),
    );

    return Semantics(
      button: true,
      selected: elegida,
      inMutuallyExclusiveGroup: true,
      label: categoria.nombre,
      excludeSemantics: true,
      child: Material(
        color: elegida ? c.tinta : c.placa,
        shape: forma,
        child: InkWell(
          onTap: alTocar,
          customBorder: forma,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 64),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              child: Row(
                children: [
                  Icon(iconoDeCategoria(categoria), size: 26, color: color),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      categoria.nombre,
                      style: texto.titleSmall!.copyWith(color: color),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
