import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:waypoint/aplicacion.dart';
import 'package:waypoint/servicios/almacen_local.dart';
import 'package:waypoint/servicios/error_api.dart';
import 'package:waypoint/servicios/repositorio_api.dart';
import 'package:waypoint/servicios/sesion.dart';

const _ana = {
  'id_usuario': 5,
  'nombre_usuario': 'Ana López',
  'correo_usuario': 'ana@ejemplo.com',
  'nombre_rol': 'usuario',
  'creacion_usuario': '2026-11-19T18:30:00Z',
};

Map<String, Object?> _reporte(int id, String titulo) => {
  'id_reporte': id,
  'titulo_reporte': titulo,
  'descripcion_reporte': 'Descripción',
  'ubicacion_reporte': 'Edificio 1',
  'latitud_reporte': null,
  'longitud_reporte': null,
  'cancelado_reporte': false,
  'razon_cancelacion_reporte': null,
  'creacion_reporte': '2026-11-19T18:30:00Z',
  'actualizacion_reporte': '2026-11-19T18:30:00Z',
  'categoria': {'id_categoria': 1, 'nombre_categoria': 'Rampas y accesos'},
  'estado': {'id_estado': 1, 'nombre_estado': 'Reportado', 'orden_estado': 1},
  'usuario': {'id_usuario': 5, 'nombre_usuario': 'Ana López'},
  'operador': null,
};

/// Un servidor de mentira que se puede apagar.
class Servidor {
  bool caido = false;
  bool tokenVencido = false;
  String titulo = 'Rampa rota en el edificio 1';

  /// Cuánto tarda en responder los catálogos, para que lleguen después de que
  /// la persona cerró la sesión.
  Duration demoraCatalogos = Duration.zero;

  /// Las peticiones que llegaron, con su token.
  final pedidas = <String>[];

  http.Response _json(Object cuerpo, [int codigo = 200]) => http.Response.bytes(
    utf8.encode(jsonEncode(cuerpo)),
    codigo,
    headers: {'content-type': 'application/json; charset=utf-8'},
  );

  Future<http.Response> responder(http.Request p) async {
    if (caido) throw http.ClientException('Connection refused');
    if (p.url.path == '/categorias' || p.url.path == '/estados') {
      await Future<void>.delayed(demoraCatalogos);
    }
    pedidas.add('${p.url.path} ${p.headers['Authorization'] ?? '-'}');
    if (tokenVencido && p.url.path != '/auth/login') {
      return _json({
        'error': {'codigo': 'NO_AUTENTICADO', 'mensaje': 'Inicia sesión'},
      }, 401);
    }
    return switch (p.url.path) {
      '/health' => _json({'estado': 'ok'}),
      '/auth/login' => _json({'token': 'tok-1', 'usuario': _ana}),
      '/auth/usuario' => _json({'usuario': _ana}),
      '/auth/logout' => http.Response('', 204),
      '/estados' => _json({
        'estados': [
          for (final (i, n) in [
            'Reportado',
            'En análisis',
            'En atención',
            'Resuelto',
          ].indexed)
            {'id_estado': i + 1, 'nombre_estado': n, 'orden_estado': i + 1},
        ],
      }),
      '/categorias' => _json({
        'categorias': [
          {'id_categoria': 1, 'nombre_categoria': 'Rampas y accesos'},
          {'id_categoria': 2, 'nombre_categoria': 'Otro'},
        ],
      }),
      '/reportes/resumen' => _json([
        {'id_estado': 1, 'total': 1},
        {'id_estado': 2, 'total': 0},
        {'id_estado': 3, 'total': 0},
        {'id_estado': 4, 'total': 0},
      ]),
      '/reportes' => _json({
        'reportes': [_reporte(7, titulo)],
      }),
      _ => _json({
        'error': {'codigo': 'RUTA_NO_ENCONTRADA', 'mensaje': 'No existe'},
      }, 404),
    };
  }

  RepositorioApi repositorio() => RepositorioApi(
    urlBase: 'http://api.prueba',
    espera: const Duration(milliseconds: 200),
    cliente: MockClient(responder),
  );
}

void main() {
  late Servidor servidor;
  late AlmacenMemoria almacen;

  setUp(() {
    servidor = Servidor();
    almacen = AlmacenMemoria();
  });

  Sesion nuevaSesion() => Sesion(
    repositorio: servidor.repositorio(),
    almacen: almacen,
    intervaloReintento: const Duration(seconds: 5),
  );

  group('sesión guardada', () {
    test('al volver a abrir la app se entra sin pedir el login', () async {
      final primera = nuevaSesion();
      await primera.iniciarSesion('ana@ejemplo.com', 'secreta123');

      // La app se cerró: una sesión nueva con lo que quedó guardado.
      final segunda = nuevaSesion();
      expect(await segunda.restaurar(), isTrue);
      expect(segunda.usuario?.nombre, 'Ana López');

      await segunda.repositorio.listarEstados();
      expect(servidor.pedidas.last, '/estados Bearer tok-1');
    });

    test('sin conexión también abre con lo guardado', () async {
      await nuevaSesion().iniciarSesion('ana@ejemplo.com', 'secreta123');
      servidor.caido = true;

      final sesion = nuevaSesion();
      expect(await sesion.restaurar(), isTrue);
      expect(sesion.usuario?.nombre, 'Ana López');
      sesion.dispose();
    });

    test(
      'cerrar sesión borra la sesión y la caché aunque no haya red',
      () async {
        final sesion = nuevaSesion();
        await sesion.iniciarSesion('ana@ejemplo.com', 'secreta123');
        await sesion.repositorio.listarReportes();
        expect(almacen.datos.keys, contains(startsWith('cache:5:')));

        servidor.caido = true;
        await sesion.cerrar();

        expect(sesion.usuario, isNull);
        expect(almacen.datos, isEmpty);
        expect(await nuevaSesion().restaurar(), isFalse);
      },
    );

    test('si el token venció, se olvida la sesión y se avisa', () async {
      await nuevaSesion().iniciarSesion('ana@ejemplo.com', 'secreta123');
      servidor.tokenVencido = true;

      final sesion = nuevaSesion();
      var avisos = 0;
      sesion.sesionVencida.addListener(() => avisos++);
      await sesion.restaurar();
      // La confirmación con el servidor va por detrás.
      await pumpEventQueue();

      expect(avisos, 1);
      expect(sesion.usuario, isNull);
      expect(await nuevaSesion().restaurar(), isFalse);
    });
  });

  group('caché', () {
    test('sin conexión responde con lo último que se consultó', () async {
      final sesion = nuevaSesion();
      await sesion.iniciarSesion('ana@ejemplo.com', 'secreta123');
      final enLinea = await sesion.repositorio.listarReportes(limite: 10);
      expect(sesion.sinConexion.value, isFalse);

      servidor.caido = true;
      final guardados = await sesion.repositorio.listarReportes(limite: 10);

      expect(sesion.sinConexion.value, isTrue);
      expect(guardados.single.titulo, enLinea.single.titulo);
      expect(guardados.single.estado.nombre, 'Reportado');
      sesion.dispose();
    });

    test('lo que nunca se consultó sigue fallando sin conexión', () async {
      final sesion = nuevaSesion();
      await sesion.iniciarSesion('ana@ejemplo.com', 'secreta123');
      servidor.caido = true;

      await expectLater(
        sesion.repositorio.listarReportes(idEstado: 3),
        throwsA(
          isA<ErrorApi>().having((e) => e.esSinConexion, 'sin conexión', true),
        ),
      );
      sesion.dispose();
    });

    test(
      'las categorías quedan guardadas al entrar, para el formulario',
      () async {
        final sesion = nuevaSesion();
        await sesion.iniciarSesion('ana@ejemplo.com', 'secreta123');
        // La carga de los catálogos va por detrás de la entrada.
        await pumpEventQueue();

        servidor.caido = true;
        final categorias = await sesion.repositorio.listarCategorias();
        expect(categorias.map((c) => c.nombre), ['Rampas y accesos', 'Otro']);
        sesion.dispose();
      },
    );

    test('si se cierra la sesión enseguida, no queda nada guardado', () async {
      servidor.demoraCatalogos = const Duration(milliseconds: 60);
      final sesion = nuevaSesion();
      await sesion.iniciarSesion('ana@ejemplo.com', 'secreta123');
      // Los catálogos todavía se están pidiendo cuando se cierra la sesión.
      await sesion.cerrar();
      await Future<void>.delayed(const Duration(milliseconds: 150));

      expect(almacen.datos, isEmpty);
    });

    test('cada cuenta tiene su propia caché', () async {
      final sesion = nuevaSesion();
      await sesion.iniciarSesion('ana@ejemplo.com', 'secreta123');
      await sesion.repositorio.listarReportes();
      await sesion.cerrar();

      // Otra persona en el mismo teléfono, sin conexión, no ve lo de Ana.
      servidor.caido = true;
      final otra = nuevaSesion();
      await expectLater(
        otra.repositorio.listarReportes(),
        throwsA(isA<ErrorApi>()),
      );
      otra.dispose();
    });

    test('al volver la conexión se quita el aviso y se recarga', () async {
      final sesion = nuevaSesion();
      await sesion.iniciarSesion('ana@ejemplo.com', 'secreta123');
      await sesion.repositorio.listarEstados();
      servidor.caido = true;
      await sesion.repositorio.listarEstados();
      expect(sesion.sinConexion.value, isTrue);

      expect(await sesion.reintentarConexion(), isFalse);
      expect(sesion.sinConexion.value, isTrue);

      servidor.caido = false;
      expect(await sesion.reintentarConexion(), isTrue);
      expect(sesion.sinConexion.value, isFalse);
      expect(sesion.cambiosReportes.value, 1);
    });
  });

  testWidgets('la app avisa sin cerrarse y se recupera cuando vuelve la red', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);

    // Ya había entrado antes: la app abre directo en el Inicio.
    await tester.runAsync(
      () => nuevaSesion().iniciarSesion('ana@ejemplo.com', 'secreta123'),
    );
    final sesion = nuevaSesion();
    await tester.runAsync(sesion.restaurar);
    await tester.pumpWidget(AplicacionWaypoint(sesion: sesion));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pumpAndSettle();

    expect(find.text('Entrar'), findsNothing);
    expect(find.text('Rampa rota en el edificio 1'), findsOneWidget);

    // Se cae la red y se recarga: sigue mostrando lo guardado, con el aviso.
    servidor.caido = true;
    sesion.avisarCambio();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pumpAndSettle();

    expect(
      find.text('Sin conexión. Ves lo último que se guardó.'),
      findsOneWidget,
    );
    expect(find.text('Rampa rota en el edificio 1'), findsOneWidget);

    // Vuelve la red con un cambio: Reintentar quita el aviso y recarga.
    servidor
      ..caido = false
      ..titulo = 'Rampa rota, ya revisada';
    await tester.tap(find.text('Reintentar'));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pumpAndSettle();

    expect(
      find.text('Sin conexión. Ves lo último que se guardó.'),
      findsNothing,
    );
    expect(find.text('Rampa rota, ya revisada'), findsOneWidget);
    sesion.dispose();
  });
}
