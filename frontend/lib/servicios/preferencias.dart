import 'dart:convert';

import 'package:flutter/material.dart';

import 'almacen_local.dart';

/// Qué tan grande se ve el texto de la app. Se suma al tamaño que ya tenga
/// configurado el teléfono.
enum TamanoTexto {
  normal(1, 'Normal'),
  grande(1.15, 'Grande'),
  muyGrande(1.3, 'Muy grande');

  const TamanoTexto(this.factor, this.nombre);

  final double factor;
  final String nombre;
}

/// Las preferencias de quien usa el teléfono, el tema y el tamaño del texto.
///
/// Se guardan en el teléfono y no dependen de la cuenta, así que siguen igual
/// después de cerrar sesión.
class Preferencias {
  Preferencias([this._almacen]);

  final AlmacenLocal? _almacen;

  static const _clave = 'preferencias';

  /// Sistema (lo que tenga el teléfono), claro u oscuro.
  final tema = ValueNotifier<ThemeMode>(ThemeMode.system);

  final tamanoTexto = ValueNotifier<TamanoTexto>(TamanoTexto.normal);

  /// Lee lo guardado. Si no hay nada o algo no se entiende, se queda con lo
  /// de siempre.
  Future<void> cargar() async {
    try {
      final texto = await _almacen?.leer(_clave);
      if (texto == null) return;
      final datos = jsonDecode(texto) as Map<String, dynamic>;
      tema.value = ThemeMode.values.firstWhere(
        (m) => m.name == datos['tema'],
        orElse: () => ThemeMode.system,
      );
      tamanoTexto.value = TamanoTexto.values.firstWhere(
        (t) => t.name == datos['tamano_texto'],
        orElse: () => TamanoTexto.normal,
      );
    } catch (_) {}
  }

  Future<void> cambiarTema(ThemeMode nuevo) async {
    tema.value = nuevo;
    await _guardar();
  }

  Future<void> cambiarTamanoTexto(TamanoTexto nuevo) async {
    tamanoTexto.value = nuevo;
    await _guardar();
  }

  // Si no se pudo guardar, el cambio se ve igual mientras la app siga abierta.
  Future<void> _guardar() async {
    try {
      await _almacen?.guardar(
        _clave,
        jsonEncode({
          'tema': tema.value.name,
          'tamano_texto': tamanoTexto.value.name,
        }),
      );
    } catch (_) {}
  }
}
