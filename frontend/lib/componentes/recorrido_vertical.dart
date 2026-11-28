import 'package:flutter/material.dart';

import '../tema/colores_waypoint.dart';
import '../utilidades/recorrido.dart';

/// El recorrido de un reporte de arriba abajo (en su página de detalle),
/// cada estado con un círculo, cuándo llegó, quién lo editó y las notas.
///
/// Las paradas por las que ya pasó llevan un ícono de "check", la actual va en amarillo
/// y las que faltan van huecas. La línea es gruesa hasta el estado actual y
/// delgada en lo que falta.
class RecorridoVertical extends StatelessWidget {
  const RecorridoVertical({super.key, required this.paradas});

  final List<ParadaRecorrido> paradas;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < paradas.length; i++)
          _Parada(
            parada: paradas[i],
            numero: i + 1,
            total: paradas.length,
            // El tramo que llega a esta parada y el que sale de ella.
            arriba: i == 0 ? null : paradas[i].situacion,
            abajo: i == paradas.length - 1 ? null : paradas[i + 1].situacion,
          ),
      ],
    );
  }
}

class _Parada extends StatelessWidget {
  const _Parada({
    required this.parada,
    required this.numero,
    required this.total,
    required this.arriba,
    required this.abajo,
  });

  final ParadaRecorrido parada;
  final int numero;
  final int total;

  /// Situación de la parada a la que llega el tramo, o null si no hay tramo.
  final SituacionParada? arriba;
  final SituacionParada? abajo;

  static const _margen = 40.0;

  String get _situacionLeida => switch (parada.situacion) {
    SituacionParada.pasada => 'completada',
    SituacionParada.actual => 'aquí va el reporte',
    SituacionParada.pendiente => 'pendiente',
  };

  @override
  Widget build(BuildContext context) {
    final c = context.colores;
    final texto = Theme.of(context).textTheme;
    final pendiente = parada.situacion == SituacionParada.pendiente;

    return MergeSemantics(
      child: Semantics(
        label:
            'Parada $numero de $total, ${parada.estado.nombre}, $_situacionLeida.',
        child: CustomPaint(
          painter: _PintorParada(
            situacion: parada.situacion,
            arriba: arriba,
            abajo: abajo,
            colores: c,
          ),
          child: Padding(
            padding: EdgeInsets.only(
              left: _margen,
              bottom: abajo == null ? 0 : 24,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ExcludeSemantics(
                  child: Text(
                    parada.estado.nombre,
                    style: texto.titleMedium!.copyWith(
                      fontSize: 18,
                      color: pendiente ? c.tinta2 : c.tinta,
                    ),
                  ),
                ),
                const SizedBox(height: 4),
                Text(parada.cuando, style: texto.bodySmall),
                for (final nota in parada.notas) ...[
                  const SizedBox(height: 8),
                  Text(nota, style: texto.bodyMedium),
                ],
                if (parada.cancelacion case final aviso?) ...[
                  const SizedBox(height: 8),
                  Text(
                    aviso,
                    style: texto.bodyMedium!.copyWith(
                      color: c.aviso,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _PintorParada extends CustomPainter {
  _PintorParada({
    required this.situacion,
    required this.arriba,
    required this.abajo,
    required this.colores,
  });

  final SituacionParada situacion;
  final SituacionParada? arriba;
  final SituacionParada? abajo;
  final ColoresWaypoint colores;

  // El círculo va a la altura del nombre de la parada (el estado del reporte).
  static const _centro = Offset(12, 12);

  // Un tramo es grueso si llega a una parada ya alcanzada.
  void _tramo(Canvas canvas, double desde, double hasta, SituacionParada a) {
    final alcanzada = a != SituacionParada.pendiente;
    final ancho = alcanzada ? 4.0 : 2.0;
    canvas.drawRect(
      Rect.fromLTRB(
        _centro.dx - ancho / 2,
        desde,
        _centro.dx + ancho / 2,
        hasta,
      ),
      Paint()..color = alcanzada ? colores.tinta : colores.linea2,
    );
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (arriba case final a?) _tramo(canvas, 0, _centro.dy, a);
    if (abajo case final a?) _tramo(canvas, _centro.dy, size.height, a);

    switch (situacion) {
      case SituacionParada.pasada:
        canvas.drawCircle(_centro, 12, Paint()..color = colores.tinta);
        _palomita(canvas);
      case SituacionParada.actual:
        canvas.drawCircle(_centro, 14, Paint()..color = colores.tinta);
        canvas.drawCircle(_centro, 10, Paint()..color = colores.guia);
      case SituacionParada.pendiente:
        // Se tapa la línea para que el círculo quede hueco.
        canvas.drawCircle(_centro, 10, Paint()..color = colores.suelo);
        canvas.drawCircle(
          _centro,
          8.5,
          Paint()
            ..color = colores.linea2
            ..style = PaintingStyle.stroke
            ..strokeWidth = 3,
        );
    }
  }

  void _palomita(Canvas canvas) {
    final trazo = Path()
      ..moveTo(_centro.dx - 4.5, _centro.dy + 0.5)
      ..lineTo(_centro.dx - 1.2, _centro.dy + 3.8)
      ..lineTo(_centro.dx + 5, _centro.dy - 3.2);
    canvas.drawPath(
      trazo,
      Paint()
        ..color = colores.suelo
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.4
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(_PintorParada anterior) {
    return anterior.situacion != situacion ||
        anterior.arriba != arriba ||
        anterior.abajo != abajo ||
        anterior.colores != colores;
  }
}
