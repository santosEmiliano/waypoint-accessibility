import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart';

import '../modelos/categoria.dart';
import '../modelos/estado.dart';
import '../modelos/evidencia.dart';
import '../modelos/movimiento.dart';
import '../modelos/registro_pendiente.dart';
import '../modelos/reporte.dart';
import '../modelos/usuario.dart';
import 'config_api.dart';
import 'error_api.dart';
import 'repositorio_waypoint.dart';

/// El repositorio que habla con la API de verdad (docs/api.md).
///
/// Guarda el token del login y lo manda en cada petición. Cualquier respuesta
/// de error se convierte en un [ErrorApi] con el código y el mensaje de la API,
/// y si no hay red o el servidor no contesta, en [ErrorApi.sinConexion].
class RepositorioApi implements RepositorioWaypoint {
  RepositorioApi({
    http.Client? cliente,
    this.urlBase = ConfigApi.urlBase,
    this.espera = const Duration(seconds: 15),
  }) : _cliente = cliente ?? http.Client();

  final http.Client _cliente;

  /// La dirección del servidor, sin la diagonal final.
  final String urlBase;

  /// Cuánto se espera una respuesta antes de darla por perdida.
  final Duration espera;

  // Las fotos tardan más en subir que una petición normal.
  Duration get _esperaSubida => espera * 4;

  /// El token de la sesión, o null si no hay sesión. La sesión lo pone al
  /// abrir la app con el que quedó guardado.
  String? token;

  /// Se llama cuando la API responde que el token ya no sirve
  /// (`401 NO_AUTENTICADO`), para que la app regrese al inicio de sesión.
  void Function()? alVencerSesion;

  // ---------------------------------------------------------------------------
  // Peticiones

  Uri _ruta(String camino, [Map<String, String>? filtros]) {
    final uri = Uri.parse('$urlBase$camino');
    return filtros == null || filtros.isEmpty
        ? uri
        : uri.replace(queryParameters: filtros);
  }

  Map<String, String> _encabezados({bool conCuerpo = false}) => {
    'Accept': 'application/json',
    if (conCuerpo) 'Content-Type': 'application/json; charset=utf-8',
    if (token case final token?) 'Authorization': 'Bearer $token',
  };

  /// Manda la petición y devuelve el JSON de la respuesta (null si es `204`).
  Future<dynamic> _pedir(
    String metodo,
    String camino, {
    Map<String, Object?>? cuerpo,
    Map<String, String>? filtros,
  }) async {
    final peticion = http.Request(metodo, _ruta(camino, filtros))
      ..headers.addAll(_encabezados(conCuerpo: cuerpo != null));
    if (cuerpo != null) peticion.body = jsonEncode(cuerpo);
    return _enviar(peticion, espera);
  }

  Future<dynamic> _enviar(http.BaseRequest peticion, Duration limite) async {
    final http.Response respuesta;
    try {
      final enviada = await _cliente.send(peticion).timeout(limite);
      respuesta = await http.Response.fromStream(enviada).timeout(limite);
    } on TimeoutException {
      throw const ErrorApi.sinConexion();
    } on http.ClientException {
      // Sin red, servidor apagado o la conexión se cortó a la mitad.
      throw const ErrorApi.sinConexion();
    }
    return _leer(respuesta);
  }

  dynamic _leer(http.Response respuesta) {
    final codigo = respuesta.statusCode;
    if (codigo == 204 || respuesta.bodyBytes.isEmpty) {
      if (codigo < 400) return null;
    }

    Object? json;
    try {
      json = jsonDecode(utf8.decode(respuesta.bodyBytes));
    } on FormatException {
      json = null;
    }

    if (codigo >= 200 && codigo < 300) {
      if (json == null) throw _respuestaRara();
      return json;
    }

    final error = json is Map<String, dynamic> && json['error'] is Map
        ? ErrorApi.desdeJson(json)
        : ErrorApi(
            codigo: codigo >= 500 ? 'ERROR_INTERNO' : 'ERROR_$codigo',
            mensaje: codigo >= 500
                ? 'Ocurrió un error en el servidor'
                : 'El servidor no aceptó la petición',
          );
    final espera = int.tryParse(respuesta.headers['retry-after'] ?? '');
    final conEspera = espera == null ? error : error.conEspera(espera);
    if (conEspera.esSesionVencida) {
      token = null;
      alVencerSesion?.call();
    }
    throw conEspera;
  }

  ErrorApi _respuestaRara() => const ErrorApi(
    codigo: 'RESPUESTA_INVALIDA',
    mensaje: 'El servidor respondió algo que la app no entiende',
  );

  // Saca lo que viene dentro de una llave, como `{ "reporte": { ... } }`.
  T _de<T>(dynamic json, String llave) {
    if (json is Map<String, dynamic> && json[llave] is T) return json[llave];
    throw _respuestaRara();
  }

  List<Map<String, dynamic>> _lista(dynamic json, String llave) =>
      _de<List<dynamic>>(json, llave).cast<Map<String, dynamic>>();

  @override
  Future<void> comprobarServidor() async {
    // Ruta pública: responde { "estado": "ok" } si el servidor está arriba.
    await _pedir('GET', '/health');
  }

  // ---------------------------------------------------------------------------
  // Sesión

  Acceso _acceso(dynamic json) {
    final acceso = Acceso(
      token: _de<String>(json, 'token'),
      usuario: Usuario.desdeJson(_de<Map<String, dynamic>>(json, 'usuario')),
    );
    token = acceso.token;
    return acceso;
  }

  @override
  Future<Acceso> iniciarSesion(String correo, String contrasena) async {
    final json = await _pedir(
      'POST',
      '/auth/login',
      cuerpo: {'correo_usuario': correo, 'contrasena_usuario': contrasena},
    );
    return _acceso(json);
  }

  RegistroPendiente _pendiente(dynamic json) {
    try {
      return RegistroPendiente.desdeJson(json as Map<String, dynamic>);
    } on TypeError {
      throw _respuestaRara();
    }
  }

  @override
  Future<RegistroPendiente> registrar(
    String nombre,
    String correo,
    String contrasena,
  ) async {
    final json = await _pedir(
      'POST',
      '/auth/registro',
      cuerpo: {
        'nombre_usuario': nombre,
        'correo_usuario': correo,
        'contrasena_usuario': contrasena,
      },
    );
    return _pendiente(json);
  }

  @override
  Future<Acceso> verificarCorreo(String correo, String codigo) async {
    // El código va como texto, porque puede empezar con ceros.
    final json = await _pedir(
      'POST',
      '/auth/verificar',
      cuerpo: {'correo_usuario': correo, 'codigo': codigo},
    );
    return _acceso(json);
  }

  @override
  Future<RegistroPendiente> reenviarCodigo(String correo) async {
    final json = await _pedir(
      'POST',
      '/auth/reenviar-codigo',
      cuerpo: {'correo_usuario': correo},
    );
    return _pendiente(json);
  }

  @override
  Future<Usuario> obtenerUsuario() async {
    final json = await _pedir('GET', '/auth/usuario');
    return Usuario.desdeJson(_de<Map<String, dynamic>>(json, 'usuario'));
  }

  @override
  Future<void> cerrarSesion() async {
    try {
      // Invalida el token también en el servidor. Responde 204 aunque el
      // token ya no sirva.
      if (token != null) await _pedir('POST', '/auth/logout');
    } finally {
      token = null;
    }
  }

  // ---------------------------------------------------------------------------
  // Catálogos

  @override
  Future<List<Categoria>> listarCategorias() async {
    final json = await _pedir('GET', '/categorias');
    return _lista(json, 'categorias').map(Categoria.desdeJson).toList();
  }

  @override
  Future<List<Estado>> listarEstados() async {
    final json = await _pedir('GET', '/estados');
    return _lista(json, 'estados').map(Estado.desdeJson).toList();
  }

  // ---------------------------------------------------------------------------
  // Reportes

  Map<String, Object?> _cuerpoReporte({
    required String titulo,
    required String descripcion,
    required int idCategoria,
    required String ubicacion,
    double? latitud,
    double? longitud,
  }) => {
    'titulo_reporte': titulo,
    'descripcion_reporte': descripcion,
    'id_categoria': idCategoria,
    'ubicacion_reporte': ubicacion,
    // Van juntas o ninguna, como pide el contrato.
    if (latitud != null && longitud != null) ...{
      'latitud_reporte': latitud,
      'longitud_reporte': longitud,
    },
  };

  Reporte _reporte(dynamic json) =>
      Reporte.desdeJson(_de<Map<String, dynamic>>(json, 'reporte'));

  @override
  Future<Reporte> crearReporte({
    required String titulo,
    required String descripcion,
    required int idCategoria,
    required String ubicacion,
    double? latitud,
    double? longitud,
  }) async {
    final json = await _pedir(
      'POST',
      '/reportes',
      cuerpo: _cuerpoReporte(
        titulo: titulo,
        descripcion: descripcion,
        idCategoria: idCategoria,
        ubicacion: ubicacion,
        latitud: latitud,
        longitud: longitud,
      ),
    );
    return _reporte(json);
  }

  // Los filtros que comparten el listado y el resumen.
  Map<String, String> _filtros({int? idCategoria, String? texto}) => {
    if (idCategoria != null) 'id_categoria': '$idCategoria',
    if (texto != null && texto.trim().isNotEmpty) 'q': texto.trim(),
  };

  @override
  Future<List<Reporte>> listarReportes({
    int? idEstado,
    int? idCategoria,
    String? texto,
    bool cancelados = false,
    int? limite,
    int desde = 0,
    OrdenReportes orden = OrdenReportes.creacion,
  }) async {
    final json = await _pedir(
      'GET',
      '/reportes',
      filtros: {
        if (idEstado != null) 'id_estado': '$idEstado',
        ..._filtros(idCategoria: idCategoria, texto: texto),
        if (cancelados) 'cancelados': 'true',
        if (limite != null) 'limite': '$limite',
        if (desde > 0) 'desde': '$desde',
        if (orden != OrdenReportes.creacion) 'orden': orden.name,
      },
    );
    return _lista(json, 'reportes').map(Reporte.desdeJson).toList();
  }

  @override
  Future<Map<int, int>> resumenReportes({
    int? idCategoria,
    String? texto,
  }) async {
    final json = await _pedir(
      'GET',
      '/reportes/resumen',
      filtros: _filtros(idCategoria: idCategoria, texto: texto),
    );
    // La lista `[{ "id_estado": 1, "total": 2 }, ...]`, sola o dentro de una
    // llave (el contrato todavía no fija cuál).
    final lista = switch (json) {
      List<dynamic>() => json,
      Map<String, dynamic>() => json.values.whereType<List<dynamic>>().first,
      _ => throw _respuestaRara(),
    };
    return {
      for (final fila in lista.cast<Map<String, dynamic>>())
        fila['id_estado'] as int: fila['total'] as int,
    };
  }

  @override
  Future<Reporte> obtenerReporte(int id) async {
    return _reporte(await _pedir('GET', '/reportes/$id'));
  }

  @override
  Future<Reporte> editarReporte(
    int id, {
    required String titulo,
    required String descripcion,
    required int idCategoria,
    required String ubicacion,
    double? latitud,
    double? longitud,
  }) async {
    final json = await _pedir(
      'PUT',
      '/reportes/$id',
      cuerpo: _cuerpoReporte(
        titulo: titulo,
        descripcion: descripcion,
        idCategoria: idCategoria,
        ubicacion: ubicacion,
        latitud: latitud,
        longitud: longitud,
      ),
    );
    return _reporte(json);
  }

  @override
  Future<Reporte> cancelarReporte(int id, {String? razon}) async {
    final json = await _pedir(
      'PATCH',
      '/reportes/$id/cancelar',
      // Sin razón se manda el cuerpo vacío.
      cuerpo: {'razon_cancelacion_reporte': ?razon},
    );
    return _reporte(json);
  }

  // ---------------------------------------------------------------------------
  // Evidencias e historial

  @override
  Future<Evidencia> subirEvidencia(
    int idReporte,
    Uint8List bytes,
    String nombreArchivo,
  ) async {
    final peticion =
        http.MultipartRequest('POST', _ruta('/reportes/$idReporte/evidencias'))
          ..headers.addAll(_encabezados())
          ..files.add(
            http.MultipartFile.fromBytes(
              'imagen',
              bytes,
              filename: nombreArchivo,
              // El dispositivo ya la convirtió a JPEG, que es lo único que
              // acepta la API.
              contentType: MediaType('image', 'jpeg'),
            ),
          );
    final json = await _enviar(peticion, _esperaSubida);
    return Evidencia.desdeJson(_de<Map<String, dynamic>>(json, 'evidencia'));
  }

  @override
  Future<List<Evidencia>> listarEvidencias(int idReporte) async {
    final json = await _pedir('GET', '/reportes/$idReporte/evidencias');
    return _lista(json, 'evidencias').map(Evidencia.desdeJson).toList();
  }

  @override
  Future<List<Movimiento>> obtenerHistorial(int idReporte) async {
    final json = await _pedir('GET', '/reportes/$idReporte/historial');
    return _lista(json, 'historial').map(Movimiento.desdeJson).toList();
  }

  // ---------------------------------------------------------------------------
  // Solo el operador

  @override
  Future<Reporte> asignarReporte(int id) async {
    return _reporte(await _pedir('PATCH', '/reportes/$id/asignar'));
  }

  @override
  Future<Reporte> cambiarEstado(
    int id,
    int idEstado, {
    String? comentario,
  }) async {
    final json = await _pedir(
      'PATCH',
      '/reportes/$id/estado',
      cuerpo: {
        'id_estado': idEstado,
        if (comentario != null && comentario.trim().isNotEmpty)
          'descripcion_historial': comentario.trim(),
      },
    );
    return _reporte(json);
  }

  @override
  Future<Movimiento> registrarAccion(int id, String descripcion) async {
    final json = await _pedir(
      'POST',
      '/reportes/$id/acciones',
      cuerpo: {'descripcion_historial': descripcion},
    );
    return Movimiento.desdeJson(_de<Map<String, dynamic>>(json, 'historial'));
  }
}
