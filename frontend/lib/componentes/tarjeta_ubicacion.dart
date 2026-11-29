import 'package:flutter/material.dart';

import '../servicios/dispositivo.dart';
import '../tema/colores_waypoint.dart';

/// En qué va la ubicación del formulario.
sealed class EstadoUbicacion {
  const EstadoUbicacion();
}

/// Todavía no se ha tomado.
class UbicacionPendiente extends EstadoUbicacion {
  const UbicacionPendiente();
}

class UbicacionBuscando extends EstadoUbicacion {
  const UbicacionBuscando();
}

class UbicacionTomada extends EstadoUbicacion {
  const UbicacionTomada(this.ubicacion, {this.guardada = false});

  final Ubicacion ubicacion;

  /// Es la que ya tenía el reporte, no una recién tomada.
  final bool guardada;
}

class UbicacionFallida extends EstadoUbicacion {
  const UbicacionFallida(this.error);

  final ErrorUbicacion error;
}

/// La tarjeta del paso 2 con la ubicación tomada por GPS, o por qué no se pudo.
class TarjetaUbicacion extends StatelessWidget {
  const TarjetaUbicacion({
    super.key,
    required this.estado,
    required this.alTomar,
    required this.alAbrirAjustes,
  });

  final EstadoUbicacion estado;
  final VoidCallback alTomar;
  final VoidCallback alAbrirAjustes;

  static String _coordenada(double valor) =>
      valor.toStringAsFixed(4).replaceFirst('-', '−');

  @override
  Widget build(BuildContext context) {
    final c = context.colores;
    final texto = Theme.of(context).textTheme;
    final apoyo = texto.bodyMedium!.copyWith(color: c.tinta2);

    final (titulo, detalles, accion) = switch (estado) {
      UbicacionPendiente() => (
        'Sin ubicación',
        ['Tómala para que el operador encuentre la barrera.'],
        _Accion('Tomar ubicación', alTomar),
      ),
      UbicacionBuscando() => ('Buscando tu ubicación…', <String>[], null),
      UbicacionTomada(:final ubicacion, :final guardada) => (
        guardada ? 'Ubicación guardada' : 'Tomamos tu ubicación',
        [
          '${_coordenada(ubicacion.latitud)}, ${_coordenada(ubicacion.longitud)}',
          if (ubicacion.precision case final metros?)
            'Precisión de ${metros.round()} m',
        ],
        _Accion('Volver a tomar', alTomar),
      ),
      UbicacionFallida(:final error) => (
        'Sin ubicación',
        [error.mensaje, 'Puedes enviar el reporte solo con la referencia.'],
        error.irAAjustes
            ? _Accion('Abrir Ajustes', alAbrirAjustes)
            : _Accion('Intentar de nuevo', alTomar),
      ),
    };

    final tomada = estado is UbicacionTomada;
    final fallo = estado is UbicacionFallida;

    final circulo = Container(
      width: 56,
      height: 56,
      decoration: BoxDecoration(
        color: tomada ? c.guia : c.placa2,
        shape: BoxShape.circle,
        border: Border.all(color: tomada ? c.sobreGuia : c.linea, width: 2),
      ),
      child: estado is UbicacionBuscando
          ? Padding(
              padding: const EdgeInsets.all(16),
              child: CircularProgressIndicator(strokeWidth: 3, color: c.tinta),
            )
          : Icon(
              fallo ? Icons.location_off_outlined : Icons.my_location,
              size: 28,
              color: tomada ? c.sobreGuia : c.tinta2,
            ),
    );

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: c.placa,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: tomada ? c.tinta : c.linea, width: 2),
      ),
      child: Row(
        children: [
          ExcludeSemantics(child: circulo),
          const SizedBox(width: 16),
          Expanded(
            child: Semantics(
              liveRegion: true,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(titulo, style: texto.titleMedium),
                  for (final linea in detalles) ...[
                    const SizedBox(height: 4),
                    Text(linea, style: apoyo),
                  ],
                ],
              ),
            ),
          ),
          if (accion != null) ...[
            const SizedBox(width: 8),
            // Con letra grande el botón se parte en dos líneas en lugar de
            // empujar el texto fuera de la tarjeta.
            Flexible(
              child: TextButton(
                onPressed: accion.alTocar,
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                ),
                child: Text(accion.texto, textAlign: TextAlign.center),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _Accion {
  const _Accion(this.texto, this.alTocar);

  final String texto;
  final VoidCallback alTocar;
}
