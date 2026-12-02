import 'package:shared_preferences/shared_preferences.dart';

/// Lo que se guarda en el teléfono, la sesión y lo último que se consultó.
///
/// Guarda textos (JSON) con una clave como el local storage de web. Las pantallas no lo
/// usan directamente, lo usan la sesión y el repositorio con caché.
abstract class AlmacenLocal {
  Future<String?> leer(String clave);

  Future<void> guardar(String clave, String valor);

  Future<void> borrar(String clave);

  /// Borra todo lo que empiece con [prefijo], por ejemplo la caché de un
  /// usuario al cerrar sesión.
  Future<void> borrarConPrefijo(String prefijo);
}

/// El almacén de verdad, con shared_preferences. En iphone y en macOS usa
/// NSUserDefaults, en web el localStorage del navegador y en Windows un
/// archivo. Así funciona igual en todas las plataformas.
class AlmacenPreferencias implements AlmacenLocal {
  // Todas las claves de Waypoint llevan este prefijo para no mezclarse con
  // las de otros paquetes.
  static const _prefijo = 'waypoint:';

  // Se crea hasta que se usa, así la app (y sus pruebas) arrancan aunque no
  // se toque lo guardado.
  late final _preferencias = SharedPreferencesAsync();

  @override
  Future<String?> leer(String clave) =>
      _preferencias.getString(_prefijo + clave);

  @override
  Future<void> guardar(String clave, String valor) =>
      _preferencias.setString(_prefijo + clave, valor);

  @override
  Future<void> borrar(String clave) => _preferencias.remove(_prefijo + clave);

  @override
  Future<void> borrarConPrefijo(String prefijo) async {
    final claves = await _preferencias.getKeys();
    for (final clave in claves) {
      if (clave.startsWith(_prefijo + prefijo)) {
        await _preferencias.remove(clave);
      }
    }
  }
}

/// En memoria, para las pruebas.
class AlmacenMemoria implements AlmacenLocal {
  final datos = <String, String>{};

  @override
  Future<String?> leer(String clave) async => datos[clave];

  @override
  Future<void> guardar(String clave, String valor) async =>
      datos[clave] = valor;

  @override
  Future<void> borrar(String clave) async => datos.remove(clave);

  @override
  Future<void> borrarConPrefijo(String prefijo) async =>
      datos.removeWhere((clave, _) => clave.startsWith(prefijo));
}
