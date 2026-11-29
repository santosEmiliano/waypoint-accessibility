import '../modelos/estado.dart';
import '../modelos/movimiento.dart';
import '../modelos/reporte.dart';
import 'fechas.dart';

/// Dónde está una parada respecto al reporte.
enum SituacionParada { pasada, actual, pendiente }

/// Una parada del recorrido de un reporte, ya lista para mostrarse.
class ParadaRecorrido {
  const ParadaRecorrido({
    required this.estado,
    required this.situacion,
    required this.cuando,
    this.notas = const [],
    this.cancelacion,
  });

  final Estado estado;
  final SituacionParada situacion;

  /// "12 nov, lo reportaste tú", "Desde el 14 nov, Luis Ortega" o "Pendiente".
  final String cuando;

  /// Lo que escribió el operador mientras el reporte estaba en esta parada.
  final List<String> notas;

  /// Si el reporte se canceló estando en esta parada, el aviso.
  final String? cancelacion;
}

/// Arma las paradas del recorrido con el historial del reporte: cuándo llegó
/// a cada una, quién hizo el movimiento y las notas que se dejaron en ella.
///
/// [idYo] es quien está viendo el reporte, o sea, el texto "tú" en lugar del nombre.
List<ParadaRecorrido> armarRecorrido({
  required List<Estado> estados,
  required Reporte reporte,
  required List<Movimiento> historial,
  required int? idYo,
  DateTime? hoy,
}) {
  final ordenados = [...estados]..sort((a, b) => a.orden.compareTo(b.orden));
  final movimientos = [...historial]
    ..sort((a, b) => a.creacion.compareTo(b.creacion));
  final actual = reporte.estado.orden;
  final ultima = ordenados.isEmpty ? 0 : ordenados.last.orden;

  // Cuándo entró a cada estado (si regresó a uno, cuenta la última vez).
  final entradas = <int, Movimiento>{};
  for (final m in movimientos) {
    final nuevo = m.estadoNuevo;
    if (nuevo != null) entradas[nuevo.orden] = m;
  }

  String fecha(DateTime d) => fechaCorta(d, hoy: hoy);
  String quien(Movimiento m) => m.usuario.id == idYo ? 'tú' : m.usuario.nombre;

  final paradas = <ParadaRecorrido>[];
  for (final estado in ordenados) {
    final orden = estado.orden;
    final situacion = orden < actual
        ? SituacionParada.pasada
        : orden == actual
        ? SituacionParada.actual
        : SituacionParada.pendiente;

    if (situacion == SituacionParada.pendiente) {
      paradas.add(
        ParadaRecorrido(
          estado: estado,
          situacion: situacion,
          cuando: reporte.cancelado ? 'No se llegó' : 'Pendiente',
        ),
      );
      continue;
    }

    // La primera parada se cuenta desde que se creó el reporte.
    final entrada = entradas[orden];
    final llegada = entrada?.creacion ?? reporte.creacion;
    final String cuando;
    if (orden == ordenados.first.orden) {
      final autor = reporte.usuario.id == idYo
          ? 'lo reportaste tú'
          : 'lo reportó ${reporte.usuario.nombre}';
      cuando = situacion == SituacionParada.actual
          ? 'Desde el ${fecha(llegada)}, $autor'
          : '${fecha(llegada)}, $autor';
    } else if (entrada == null) {
      cuando = fecha(llegada);
    } else if (situacion == SituacionParada.pasada) {
      final nombre = quien(entrada);
      cuando = nombre == 'tú'
          ? '${fecha(llegada)}, tú'
          : '${fecha(llegada)}, $nombre, operador';
    } else if (orden == ultima) {
      cuando = 'El ${fecha(llegada)}, ${quien(entrada)}';
    } else {
      cuando = 'Desde el ${fecha(llegada)}, ${quien(entrada)}';
    }

    // Las notas van de que llegó a esta parada a que llegó a la siguiente.
    final salida = situacion == SituacionParada.actual
        ? null
        : entradas.entries
              .where((e) => e.key > orden)
              .map((e) => e.value.creacion)
              .fold<DateTime?>(
                null,
                (antes, d) => antes == null || d.isBefore(antes) ? d : antes,
              );
    bool dentro(Movimiento m) =>
        !m.creacion.isBefore(llegada) &&
        (salida == null || m.creacion.isBefore(salida));

    final notas = <String>[
      if (entrada?.descripcion case final nota? when nota.trim().isNotEmpty)
        nota,
      for (final m in movimientos)
        if (m != entrada && dentro(m))
          if (m.tipo == 'asignacion')
            '${m.usuario.id == idYo ? 'Tomaste' : '${m.usuario.nombre} tomó'} el reporte.'
          else if (m.tipo == 'accion_correctiva' &&
              (m.descripcion?.trim().isNotEmpty ?? false))
            m.descripcion!,
    ];

    final cancelacion = reporte.cancelado && situacion == SituacionParada.actual
        ? _avisoCancelacion(reporte, movimientos, idYo, fecha)
        : null;

    paradas.add(
      ParadaRecorrido(
        estado: estado,
        situacion: situacion,
        cuando: cuando,
        notas: notas,
        cancelacion: cancelacion,
      ),
    );
  }
  return paradas;
}

String _avisoCancelacion(
  Reporte reporte,
  List<Movimiento> movimientos,
  int? idYo,
  String Function(DateTime) fecha,
) {
  final m = movimientos.where((m) => m.tipo == 'cancelacion').lastOrNull;
  final cuando = fecha(m?.creacion ?? reporte.actualizacion);
  final quien = m == null
      ? 'Se canceló'
      : m.usuario.id == idYo
      ? 'Lo cancelaste'
      : 'Lo canceló ${m.usuario.nombre}';
  // Sin el punto final, que ya lo pone la frase.
  final razon = (reporte.razonCancelacion ?? '').trim().replaceAll(
    RegExp(r'\.+$'),
    '',
  );
  return razon.isEmpty ? '$quien el $cuando.' : '$quien el $cuando: $razon.';
}
