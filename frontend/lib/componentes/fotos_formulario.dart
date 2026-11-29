import 'package:flutter/material.dart';

import '../modelos/evidencia.dart';
import '../servicios/config_api.dart';
import '../servicios/dispositivo.dart';
import '../tema/colores_waypoint.dart';

/// Las miniaturas de las fotos del formulario. La primera es la portada.
///
/// Las que ya se enviaron ([enviadas]) no llevan botón de quitar, porque la API
/// no deja borrar fotos, las nuevas sí.
class FotosFormulario extends StatelessWidget {
  const FotosFormulario({
    super.key,
    this.enviadas = const [],
    required this.nuevas,
    required this.alQuitar,
  });

  final List<Evidencia> enviadas;
  final List<FotoElegida> nuevas;

  /// Recibe la posición de la foto dentro de [nuevas].
  final ValueChanged<int> alQuitar;

  static const _lado = 96.0;

  @override
  Widget build(BuildContext context) {
    final total = enviadas.length + nuevas.length;
    var posicion = 0;

    Widget miniatura(Widget imagen, {VoidCallback? alQuitar}) {
      posicion++;
      return _Miniatura(
        imagen: imagen,
        numero: posicion,
        total: total,
        alQuitar: alQuitar,
      );
    }

    return Wrap(
      spacing: 16,
      runSpacing: 16,
      children: [
        for (final evidencia in enviadas)
          miniatura(
            Image.network(
              ConfigApi.archivo(evidencia.ruta),
              width: _lado,
              height: _lado,
              fit: BoxFit.cover,
              excludeFromSemantics: true,
              errorBuilder: (context, error, pila) => const _SinImagen(),
            ),
          ),
        for (var i = 0; i < nuevas.length; i++)
          miniatura(
            Image.memory(
              nuevas[i].bytes,
              width: _lado,
              height: _lado,
              fit: BoxFit.cover,
              excludeFromSemantics: true,
              errorBuilder: (context, error, pila) => const _SinImagen(),
            ),
            alQuitar: () => alQuitar(i),
          ),
      ],
    );
  }
}

class _Miniatura extends StatelessWidget {
  const _Miniatura({
    required this.imagen,
    required this.numero,
    required this.total,
    this.alQuitar,
  });

  final Widget imagen;
  final int numero;
  final int total;
  final VoidCallback? alQuitar;

  @override
  Widget build(BuildContext context) {
    final c = context.colores;
    final texto = Theme.of(context).textTheme;
    final portada = numero == 1;
    const lado = FotosFormulario._lado;

    return SizedBox(
      // Espacio de sobra para el botón de quitar, que sale de la esquina.
      width: lado + 16,
      height: lado + 16,
      child: Stack(
        children: [
          Positioned(
            left: 0,
            top: 16,
            child: Semantics(
              image: true,
              label: [
                'Foto $numero de $total',
                if (portada) 'portada',
                if (alQuitar == null) 'ya enviada',
              ].join(', '),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(14),
                child: SizedBox.square(dimension: lado, child: imagen),
              ),
            ),
          ),
          if (portada)
            Positioned(
              left: 8,
              bottom: 8,
              child: ExcludeSemantics(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: c.placa,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text('Portada', style: texto.labelSmall),
                ),
              ),
            ),
          if (alQuitar != null)
            Positioned(
              right: 0,
              top: 0,
              child: Tooltip(
                message: 'Quitar la foto $numero',
                // El círculo se ve de 32, pero se puede tocar en 44.
                child: InkResponse(
                  onTap: alQuitar,
                  radius: 22,
                  child: SizedBox.square(
                    dimension: 44,
                    child: Center(
                      child: Container(
                        width: 32,
                        height: 32,
                        decoration: BoxDecoration(
                          color: c.tinta,
                          shape: BoxShape.circle,
                        ),
                        child: Icon(Icons.close, size: 18, color: c.suelo),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _SinImagen extends StatelessWidget {
  const _SinImagen();

  @override
  Widget build(BuildContext context) {
    final c = context.colores;
    return ColoredBox(
      color: c.placa2,
      child: Center(
        child: Icon(Icons.image_outlined, size: 30, color: c.tinta2),
      ),
    );
  }
}
