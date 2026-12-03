import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:waypoint/servicios/error_api.dart';
import 'package:waypoint/servicios/repositorio_api.dart';
import 'package:waypoint/servicios/repositorio_waypoint.dart';

// Respuestas con la forma del contrato (docs/api.md).
const _usuario = {
  'id_usuario': 5,
  'nombre_usuario': 'Ana López',
  'correo_usuario': 'ana@ejemplo.com',
  'nombre_rol': 'usuario',
  'creacion_usuario': '2026-11-19T18:30:00Z',
};

const _reporte = {
  'id_reporte': 7,
  'titulo_reporte': 'Rampa rota en el edificio 1',
  'descripcion_reporte': 'La rampa tiene una grieta.',
  'ubicacion_reporte': 'Edificio 1, entrada norte',
  'latitud_reporte': 21.91356,
  'longitud_reporte': -102.31502,
  'cancelado_reporte': false,
  'razon_cancelacion_reporte': null,
  'creacion_reporte': '2026-11-19T18:30:00Z',
  'actualizacion_reporte': '2026-11-19T18:30:00Z',
  'categoria': {'id_categoria': 1, 'nombre_categoria': 'Rampas y accesos'},
  'estado': {'id_estado': 1, 'nombre_estado': 'Reportado', 'orden_estado': 1},
  'usuario': {'id_usuario': 5, 'nombre_usuario': 'Ana López'},
  'operador': null,
};

http.Response _json(Object cuerpo, [int codigo = 200]) => http.Response.bytes(
  utf8.encode(jsonEncode(cuerpo)),
  codigo,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

http.Response _error(int codigo, String clave, String mensaje, [Map? campos]) =>
    _json({
      'error': {'codigo': clave, 'mensaje': mensaje, 'campos': ?campos},
    }, codigo);

void main() {
  // Lo último que recibió el servidor simulado.
  late http.Request pedida;

  RepositorioApi repo(
    FutureOr<http.Response> Function(http.Request) responder,
  ) {
    return RepositorioApi(
      urlBase: 'http://api.prueba',
      espera: const Duration(milliseconds: 200),
      cliente: MockClient((peticion) async {
        pedida = peticion;
        return responder(peticion);
      }),
    );
  }

  test(
    'el login guarda el token y lo manda en las siguientes peticiones',
    () async {
      final api = repo((p) {
        if (p.url.path == '/auth/login') {
          return _json({'token': 'abc123', 'usuario': _usuario});
        }
        return _json({
          'categorias': [
            {'id_categoria': 1, 'nombre_categoria': 'Rampas y accesos'},
          ],
        });
      });

      final acceso = await api.iniciarSesion('ana@ejemplo.com', 'secreta123');
      expect(pedida.method, 'POST');
      expect(jsonDecode(pedida.body), {
        'correo_usuario': 'ana@ejemplo.com',
        'contrasena_usuario': 'secreta123',
      });
      expect(pedida.headers['Authorization'], isNull);
      expect(acceso.usuario.nombre, 'Ana López');
      expect(api.token, 'abc123');

      final categorias = await api.listarCategorias();
      expect(pedida.url.toString(), 'http://api.prueba/categorias');
      expect(pedida.headers['Authorization'], 'Bearer abc123');
      expect(categorias.single.nombre, 'Rampas y accesos');
    },
  );

  test('un error de validación trae el problema de cada campo', () async {
    final api = repo(
      (_) => _error(400, 'VALIDACION', 'Hay campos inválidos', {
        'correo_usuario': 'Formato inválido',
      }),
    );

    await expectLater(
      api.registrar('Ana', 'ana', 'secreta123'),
      throwsA(
        isA<ErrorApi>()
            .having((e) => e.codigo, 'codigo', 'VALIDACION')
            .having(
              (e) => e.campos['correo_usuario'],
              'campo',
              'Formato inválido',
            ),
      ),
    );
  });

  test('con el token vencido borra la sesión y avisa', () async {
    var avisos = 0;
    final api = repo((p) {
      if (p.url.path == '/auth/login') {
        return _json({'token': 'abc123', 'usuario': _usuario});
      }
      return _error(401, 'NO_AUTENTICADO', 'Inicia sesión otra vez');
    })..alVencerSesion = () => avisos++;
    await api.iniciarSesion('ana@ejemplo.com', 'secreta123');

    await expectLater(
      api.listarEstados(),
      throwsA(
        isA<ErrorApi>().having((e) => e.esSesionVencida, 'vencida', true),
      ),
    );
    expect(api.token, isNull);
    expect(avisos, 1);
  });

  test('el registro queda pendiente y todavía no hay token', () async {
    final api = repo(
      (_) => _json({
        'mensaje': 'Te mandamos un código a tu correo',
        'correo_usuario': 'ana@ejemplo.com',
        'vence_en_segundos': 600,
        'reenviar_en_segundos': 60,
      }, 202),
    );

    final pendiente = await api.registrar(
      'Ana López',
      'ana@ejemplo.com',
      'secreta123',
    );

    expect(pedida.method, 'POST');
    expect(pedida.url.path, '/auth/registro');
    expect(jsonDecode(pedida.body), {
      'nombre_usuario': 'Ana López',
      'correo_usuario': 'ana@ejemplo.com',
      'contrasena_usuario': 'secreta123',
    });
    expect(pendiente.correo, 'ana@ejemplo.com');
    expect(pendiente.venceEnSegundos, 600);
    expect(pendiente.reenviarEnSegundos, 60);
    expect(api.token, isNull);
  });

  test('verificar manda el código como texto y guarda el token', () async {
    final api = repo(
      (_) => _json({'token': 'abc123', 'usuario': _usuario}, 201),
    );

    final acceso = await api.verificarCorreo('ana@ejemplo.com', '042817');

    expect(pedida.url.path, '/auth/verificar');
    // Con ceros al inicio: tiene que seguir siendo texto.
    expect(jsonDecode(pedida.body), {
      'correo_usuario': 'ana@ejemplo.com',
      'codigo': '042817',
    });
    expect(acceso.usuario.nombre, 'Ana López');
    expect(api.token, 'abc123');
  });

  test('reenviar el código solo manda el correo', () async {
    final api = repo(
      (_) => _json({
        'mensaje': 'Te mandamos un código a tu correo',
        'correo_usuario': 'ana@ejemplo.com',
        'vence_en_segundos': 600,
        'reenviar_en_segundos': 60,
      }, 202),
    );

    final pendiente = await api.reenviarCodigo('ana@ejemplo.com');

    expect(pedida.url.path, '/auth/reenviar-codigo');
    expect(jsonDecode(pedida.body), {'correo_usuario': 'ana@ejemplo.com'});
    expect(pendiente.reenviarEnSegundos, 60);
  });

  test('un código incorrecto trae los intentos que quedan', () async {
    final api = repo(
      (_) => _json({
        'error': {
          'codigo': 'CODIGO_INCORRECTO',
          'mensaje': 'El código no es correcto',
          'intentos_restantes': 3,
        },
      }, 422),
    );

    await expectLater(
      api.verificarCorreo('ana@ejemplo.com', '111111'),
      throwsA(
        isA<ErrorApi>()
            .having((e) => e.esCodigoIncorrecto, 'incorrecto', true)
            .having((e) => e.intentosRestantes, 'intentos', 3),
      ),
    );
  });

  test('pedir otro código muy pronto trae los segundos de espera', () async {
    final api = repo(
      (_) => http.Response.bytes(
        utf8.encode(
          jsonEncode({
            'error': {
              'codigo': 'DEMASIADOS_CODIGOS',
              'mensaje': 'Espera un momento antes de pedir otro código',
            },
          }),
        ),
        429,
        headers: {
          'content-type': 'application/json; charset=utf-8',
          'retry-after': '37',
        },
      ),
    );

    await expectLater(
      api.reenviarCodigo('ana@ejemplo.com'),
      throwsA(
        isA<ErrorApi>()
            .having((e) => e.esDemasiadosCodigos, 'demasiados', true)
            .having((e) => e.reintentarEnSegundos, 'espera', 37),
      ),
    );
  });

  test('un login incorrecto no se confunde con la sesión vencida', () async {
    var avisos = 0;
    final api = repo(
      (_) => _error(
        401,
        'CREDENCIALES_INVALIDAS',
        'Correo o contraseña incorrectos',
      ),
    )..alVencerSesion = () => avisos++;

    await expectLater(
      api.iniciarSesion('ana@ejemplo.com', 'mala'),
      throwsA(
        isA<ErrorApi>().having(
          (e) => e.mensaje,
          'mensaje',
          'Correo o contraseña incorrectos',
        ),
      ),
    );
    expect(avisos, 0);
  });

  test('sin red o sin respuesta es un error sin conexión', () async {
    final caido = repo((_) => throw http.ClientException('Connection refused'));
    await expectLater(
      caido.listarEstados(),
      throwsA(
        isA<ErrorApi>().having((e) => e.esSinConexion, 'sin conexión', true),
      ),
    );

    final lento = repo((_) async {
      await Future<void>.delayed(const Duration(seconds: 1));
      return _json({'estados': []});
    });
    await expectLater(
      lento.listarEstados(),
      throwsA(
        isA<ErrorApi>().having((e) => e.esSinConexion, 'sin conexión', true),
      ),
    );
  });

  test('una falla del servidor sin JSON da un mensaje genérico', () async {
    final api = repo((_) => http.Response('<html>Bad Gateway</html>', 502));

    await expectLater(
      api.listarEstados(),
      throwsA(
        isA<ErrorApi>()
            .having((e) => e.codigo, 'codigo', 'ERROR_INTERNO')
            .having(
              (e) => e.mensaje,
              'mensaje',
              'Ocurrió un error en el servidor',
            ),
      ),
    );
  });

  test('el listado manda los filtros y la página en la URL', () async {
    final api = repo(
      (_) => _json({
        'reportes': [_reporte],
      }),
    );

    final reportes = await api.listarReportes(
      idEstado: 2,
      idCategoria: 3,
      texto: '  rampa ',
      cancelados: true,
      limite: 10,
      desde: 20,
      orden: OrdenReportes.actualizacion,
    );

    expect(pedida.url.path, '/reportes');
    expect(pedida.url.queryParameters, {
      'id_estado': '2',
      'id_categoria': '3',
      'q': 'rampa',
      'cancelados': 'true',
      'limite': '10',
      'desde': '20',
      'orden': 'actualizacion',
    });
    expect(reportes.single.titulo, 'Rampa rota en el edificio 1');

    // Sin filtros no manda nada de más.
    await api.listarReportes();
    expect(pedida.url.query, isEmpty);
  });

  test('el resumen acepta la lista sola o dentro de una llave', () async {
    const filas = [
      {'id_estado': 1, 'total': 2},
      {'id_estado': 4, 'total': 0},
    ];
    expect(await repo((_) => _json(filas)).resumenReportes(), {1: 2, 4: 0});
    expect(
      await repo((_) => _json({'resumen': filas}))
          .resumenReportes(texto: 'baño'),
      {1: 2, 4: 0},
    );
    expect(pedida.url.queryParameters, {'q': 'baño'});
  });

  test('crear un reporte sin ubicación no manda coordenadas', () async {
    final api = repo((_) => _json({'reporte': _reporte}, 201));

    await api.crearReporte(
      titulo: 'Rampa rota',
      descripcion: 'Tiene una grieta.',
      idCategoria: 1,
      ubicacion: 'Edificio 1',
    );

    expect(pedida.method, 'POST');
    expect(pedida.headers['Content-Type'], startsWith('application/json'));
    expect(jsonDecode(pedida.body), {
      'titulo_reporte': 'Rampa rota',
      'descripcion_reporte': 'Tiene una grieta.',
      'id_categoria': 1,
      'ubicacion_reporte': 'Edificio 1',
    });
  });

  test('cancelar sin razón manda el cuerpo vacío', () async {
    final api = repo((_) => _json({'reporte': _reporte}));

    await api.cancelarReporte(7);
    expect(pedida.method, 'PATCH');
    expect(pedida.url.path, '/reportes/7/cancelar');
    expect(jsonDecode(pedida.body), <String, dynamic>{});

    await api.cancelarReporte(7, razon: 'Ya lo arreglaron');
    expect(jsonDecode(pedida.body), {
      'razon_cancelacion_reporte': 'Ya lo arreglaron',
    });
  });

  test('la foto se sube como multipart en el campo imagen y en JPEG', () async {
    final api = repo((p) {
      if (p.url.path == '/auth/login') {
        return _json({'token': 'abc123', 'usuario': _usuario});
      }
      return _json({
        'evidencia': {
          'id_evidencia': 31,
          'tipo_evidencia': 'reporte',
          'ruta_evidencia': '/uploads/foto.jpg',
          'creacion_evidencia': '2026-11-19T18:32:00Z',
          'usuario': {'id_usuario': 5, 'nombre_usuario': 'Ana López'},
        },
      }, 201);
    });
    await api.iniciarSesion('ana@ejemplo.com', 'secreta123');

    final evidencia = await api.subirEvidencia(
      7,
      Uint8List.fromList([0xFF, 0xD8, 0xFF]),
      'foto.jpg',
    );

    expect(pedida.url.path, '/reportes/7/evidencias');
    expect(pedida.headers['Authorization'], 'Bearer abc123');
    expect(pedida.headers['content-type'], startsWith('multipart/form-data'));
    final cuerpo = latin1.decode(pedida.bodyBytes);
    expect(cuerpo, contains('name="imagen"; filename="foto.jpg"'));
    expect(cuerpo.toLowerCase(), contains('content-type: image/jpeg'));
    expect(evidencia.ruta, '/uploads/foto.jpg');
  });

  test('el operador manda el estado de destino y el comentario', () async {
    final api = repo((p) {
      if (p.url.path.endsWith('/acciones')) {
        return _json({
          'historial': {
            'id_historial': 9,
            'tipo_historial': 'accion_correctiva',
            'estado_anterior': null,
            'estado_nuevo': null,
            'descripcion_historial': 'Se puso una rampa',
            'creacion_historial': '2026-11-20T09:15:00Z',
            'usuario': {'id_usuario': 12, 'nombre_usuario': 'Operador'},
          },
        }, 201);
      }
      return _json({'reporte': _reporte});
    });

    await api.cambiarEstado(7, 2, comentario: ' Se revisó ');
    expect(pedida.method, 'PATCH');
    expect(pedida.url.path, '/reportes/7/estado');
    expect(jsonDecode(pedida.body), {
      'id_estado': 2,
      'descripcion_historial': 'Se revisó',
    });

    await api.asignarReporte(7);
    expect(pedida.url.path, '/reportes/7/asignar');

    final accion = await api.registrarAccion(7, 'Se puso una rampa');
    expect(jsonDecode(pedida.body), {
      'descripcion_historial': 'Se puso una rampa',
    });
    expect(accion.tipo, 'accion_correctiva');
  });

  test('cerrar sesión avisa al servidor y olvida el token', () async {
    final api = repo((p) {
      if (p.url.path == '/auth/login') {
        return _json({'token': 'abc123', 'usuario': _usuario});
      }
      return http.Response('', 204);
    });
    await api.iniciarSesion('ana@ejemplo.com', 'secreta123');

    await api.cerrarSesion();
    expect(pedida.url.path, '/auth/logout');
    expect(pedida.headers['Authorization'], 'Bearer abc123');
    expect(api.token, isNull);
  });
}
