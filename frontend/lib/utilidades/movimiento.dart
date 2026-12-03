import 'package:flutter/widgets.dart';

/// Si la persona pidió menos movimiento en su teléfono.
///
/// Flutter separa dos ajustes: "Quitar animaciones" de Android
/// (`disableAnimations`) y "Reducir movimiento" de iOS (`reduceMotion`). En
/// iPhone solo llega el segundo, así que hay que revisar los dos.
bool pidioMenosMovimiento() {
  final ajustes =
      WidgetsBinding.instance.platformDispatcher.accessibilityFeatures;
  return ajustes.reduceMotion || ajustes.disableAnimations;
}
