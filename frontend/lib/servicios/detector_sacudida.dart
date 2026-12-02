import 'dart:math' as math;

/// Decide si el teléfono se está agitando según lo que mide el
/// acelerómetro.
///
/// Recibe la aceleración sin la gravedad, un teléfono quieto o que va en la
/// mano al caminar casi no pasa de 4 m/s², y al agitarlo se llega a 20 o más.
/// Una sacudida son varios golpes fuertes seguidos, no uno solo, para que un
/// tropiezo o dejar el teléfono en la mesa no actualice la pantalla.
class DetectorDeSacudida {
  DetectorDeSacudida({
    this.umbral = 12,
    this.golpes = 3,
    this.ventana = const Duration(milliseconds: 900),
    this.entreGolpes = const Duration(milliseconds: 100),
    this.pausa = const Duration(seconds: 2),
  });

  /// Aceleración (m/s², sin gravedad) a partir de la cual cuenta como golpe.
  final double umbral;

  /// Cuántos golpes seguidos hacen una sacudida.
  final int golpes;

  /// Tiempo en el que tienen que caer esos golpes.
  final Duration ventana;

  /// Un mismo movimiento da varias lecturas por encima del umbral, así que se cuenta
  /// una sola por cada tanto tiempo.
  final Duration entreGolpes;

  /// Después de una sacudida se ignora lo que venga, para no actualizar dos
  /// veces con un solo movimiento.
  final Duration pausa;

  final _golpes = <DateTime>[];
  DateTime? _hastaCuando;

  /// Registra una lectura. Regresa true cuando con ella se completa una
  /// sacudida.
  bool registrar(double x, double y, double z, DateTime ahora) {
    if (_hastaCuando case final hasta? when ahora.isBefore(hasta)) return false;

    final fuerza = math.sqrt(x * x + y * y + z * z);
    if (fuerza < umbral) return false;
    if (_golpes.isNotEmpty && ahora.difference(_golpes.last) < entreGolpes) {
      return false;
    }

    _golpes
      ..add(ahora)
      ..removeWhere((golpe) => ahora.difference(golpe) > ventana);
    if (_golpes.length < golpes) return false;

    _golpes.clear();
    _hastaCuando = ahora.add(pausa);
    return true;
  }
}
