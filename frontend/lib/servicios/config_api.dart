/// Datos de conexión con la API.
class ConfigApi {
  // Se cambia al compilar: flutter run --dart-define=API_URL=http://192.168.1.10:3000
  static const urlBase = String.fromEnvironment(
    'API_URL',
    defaultValue: 'http://localhost:3000',
  );

  /// Con `--dart-define=DATOS_FALSOS=true` la app usa los datos de ejemplo
  /// en memoria en lugar de la API, para probar sin el servidor.
  static const datosFalsos = bool.fromEnvironment('DATOS_FALSOS');

  /// Arma la dirección completa de una ruta.
  static Uri ruta(String camino, [Map<String, String>? filtros]) {
    return Uri.parse('$urlBase$camino').replace(queryParameters: filtros);
  }

  /// Dirección completa de un archivo que sirve la API, como las fotos, que
  /// vienen como `/uploads/foto.jpg`.
  static String archivo(String ruta) {
    if (ruta.startsWith('http')) return ruta;
    return '$urlBase${ruta.startsWith('/') ? '' : '/'}$ruta';
  }
}
