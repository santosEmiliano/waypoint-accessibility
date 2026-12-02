import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

import 'package:waypoint/servicios/almacen_local.dart';

void main() {
  setUp(() {
    // shared_preferences en memoria, sin el teléfono.
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
  });

  test('guarda, lee y borra con shared_preferences', () async {
    final almacen = AlmacenPreferencias();

    expect(await almacen.leer('sesion'), isNull);
    await almacen.guardar('sesion', '{"token":"abc"}');
    expect(await almacen.leer('sesion'), '{"token":"abc"}');

    await almacen.borrar('sesion');
    expect(await almacen.leer('sesion'), isNull);
  });

  test('borrar por prefijo solo toca las claves de ese usuario', () async {
    final almacen = AlmacenPreferencias();
    await almacen.guardar('cache:5:estados', '[]');
    await almacen.guardar('cache:5:reportes', '[]');
    await almacen.guardar('cache:6:estados', '[]');
    await almacen.guardar('sesion', '{}');

    await almacen.borrarConPrefijo('cache:5:');

    expect(await almacen.leer('cache:5:estados'), isNull);
    expect(await almacen.leer('cache:5:reportes'), isNull);
    expect(await almacen.leer('cache:6:estados'), '[]');
    expect(await almacen.leer('sesion'), '{}');
  });
}
