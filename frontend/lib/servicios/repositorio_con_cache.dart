import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../modelos/categoria.dart';
import '../modelos/estado.dart';
import '../modelos/evidencia.dart';
import '../modelos/movimiento.dart';
import '../modelos/registro_pendiente.dart';
import '../modelos/reporte.dart';
import '../modelos/usuario.dart';
import 'almacen_local.dart';
import 'error_api.dart';
import 'repositorio_waypoint.dart';

/// Envuelve al repositorio de la API y guarda en el teléfono lo último que se
/// consultó. Si no hay conexión, responde con lo guardado en lugar de fallar y
/// lo avisa en [sinConexion].
///
/// Solo guarda las consultas. Crear, editar o mover un reporte necesita al
/// servidor obligatoriamente. Sin conexión esas acciones fallan con su mensaje
/// y no se pierde nada, porque el formulario sigue abierto con lo escrito.
class RepositorioConCache implements RepositorioWaypoint {
  RepositorioConCache(
    this._interior,
    this._almacen, {
    required this.sinConexion,
  });

  final RepositorioWaypoint _interior;
  final AlmacenLocal _almacen;

  /// true mientras la última petición no pudo llegar al servidor.
  final ValueNotifier<bool> sinConexion;

  /// De quién es la caché. Cada usuario tiene la suya, para que al cambiar de
  /// cuenta en el mismo teléfono no se vean los reportes de otra persona.
  int? idUsuario;

  static const prefijoCache = 'cache:';

  String? _clave(String nombre) =>
      idUsuario == null ? null : '$prefijoCache$idUsuario:$nombre';

  /// Borra la caché de un usuario (al cerrar sesión).
  Future<void> borrarCache(int idUsuario) =>
      _almacen.borrarConPrefijo('$prefijoCache$idUsuario:');

  // Pide al servidor y guarda la respuesta. Sin conexión, devuelve lo guardado
  // con esa clave, si no hay nada guardado, deja pasar el error.
  Future<T> _consultar<T>(
    String nombre,
    Future<T> Function() pedir, {
    required Object? Function(T valor) aJson,
    required T Function(dynamic json) deJson,
  }) async {
    final clave = _clave(nombre);
    try {
      final valor = await pedir();
      sinConexion.value = false;
      // Si mientras tanto se cerró la sesión o se cambió de cuenta, la respuesta
      // ya no se guarda, la caché de esa cuenta se acaba de borrar.
      if (clave != null && clave == _clave(nombre)) {
        // Si no se pudo guardar, la consulta igual salió bien.
        try {
          await _almacen.guardar(clave, jsonEncode(aJson(valor)));
        } catch (_) {}
      }
      return valor;
    } on ErrorApi catch (error) {
      if (!error.esSinConexion) rethrow;
      sinConexion.value = true;
      final guardado = clave == null ? null : await _leerSeguro(clave);
      if (guardado == null) rethrow;
      return deJson(jsonDecode(guardado));
    }
  }

  Future<String?> _leerSeguro(String clave) async {
    try {
      return await _almacen.leer(clave);
    } catch (_) {
      return null;
    }
  }

  // Las acciones no se guardan, solo se registra si hubo conexión.
  Future<T> _accion<T>(Future<T> Function() pedir) async {
    try {
      final valor = await pedir();
      sinConexion.value = false;
      return valor;
    } on ErrorApi catch (error) {
      if (error.esSinConexion) sinConexion.value = true;
      rethrow;
    }
  }

  static List<Map<String, dynamic>> _lista(dynamic json) =>
      (json as List<dynamic>).cast<Map<String, dynamic>>();

  @override
  Future<void> comprobarServidor() => _accion(_interior.comprobarServidor);

  @override
  Future<Acceso> iniciarSesion(String correo, String contrasena) =>
      _accion(() => _interior.iniciarSesion(correo, contrasena));

  @override
  Future<RegistroPendiente> registrar(
    String nombre,
    String correo,
    String contrasena,
  ) => _accion(() => _interior.registrar(nombre, correo, contrasena));

  @override
  Future<Acceso> verificarCorreo(String correo, String codigo) =>
      _accion(() => _interior.verificarCorreo(correo, codigo));

  @override
  Future<RegistroPendiente> reenviarCodigo(String correo) =>
      _accion(() => _interior.reenviarCodigo(correo));

  @override
  Future<Usuario> obtenerUsuario() => _consultar(
    'usuario',
    _interior.obtenerUsuario,
    aJson: (u) => u.toJson(),
    deJson: (j) => Usuario.desdeJson(j as Map<String, dynamic>),
  );

  @override
  Future<void> cerrarSesion() => _interior.cerrarSesion();

  @override
  Future<List<Categoria>> listarCategorias() => _consultar(
    'categorias',
    _interior.listarCategorias,
    aJson: (l) => [for (final c in l) c.toJson()],
    deJson: (j) => _lista(j).map(Categoria.desdeJson).toList(),
  );

  @override
  Future<List<Estado>> listarEstados() => _consultar(
    'estados',
    _interior.listarEstados,
    aJson: (l) => [for (final e in l) e.toJson()],
    deJson: (j) => _lista(j).map(Estado.desdeJson).toList(),
  );

  @override
  Future<Reporte> crearReporte({
    required String titulo,
    required String descripcion,
    required int idCategoria,
    required String ubicacion,
    double? latitud,
    double? longitud,
  }) => _accion(
    () => _interior.crearReporte(
      titulo: titulo,
      descripcion: descripcion,
      idCategoria: idCategoria,
      ubicacion: ubicacion,
      latitud: latitud,
      longitud: longitud,
    ),
  );

  @override
  Future<List<Reporte>> listarReportes({
    int? idEstado,
    int? idCategoria,
    String? texto,
    bool cancelados = false,
    int? limite,
    int desde = 0,
    OrdenReportes orden = OrdenReportes.creacion,
  }) => _consultar(
    // Cada combinación de filtros y página se guarda aparte.
    'reportes:${[idEstado, idCategoria, texto?.trim() ?? '', cancelados, limite, desde, orden.name].join('|')}',
    () => _interior.listarReportes(
      idEstado: idEstado,
      idCategoria: idCategoria,
      texto: texto,
      cancelados: cancelados,
      limite: limite,
      desde: desde,
      orden: orden,
    ),
    aJson: (l) => [for (final r in l) r.toJson()],
    deJson: (j) => _lista(j).map(Reporte.desdeJson).toList(),
  );

  @override
  Future<Map<int, int>> resumenReportes({int? idCategoria, String? texto}) =>
      _consultar(
        'resumen:${[idCategoria, texto?.trim() ?? ''].join('|')}',
        () => _interior.resumenReportes(idCategoria: idCategoria, texto: texto),
        // Las llaves de un JSON son texto.
        aJson: (m) => {for (final e in m.entries) '${e.key}': e.value},
        deJson: (j) => {
          for (final e in (j as Map<String, dynamic>).entries)
            int.parse(e.key): e.value as int,
        },
      );

  @override
  Future<Reporte> obtenerReporte(int id) => _consultar(
    'reporte:$id',
    () => _interior.obtenerReporte(id),
    aJson: (r) => r.toJson(),
    deJson: (j) => Reporte.desdeJson(j as Map<String, dynamic>),
  );

  @override
  Future<Reporte> editarReporte(
    int id, {
    required String titulo,
    required String descripcion,
    required int idCategoria,
    required String ubicacion,
    double? latitud,
    double? longitud,
  }) => _accion(
    () => _interior.editarReporte(
      id,
      titulo: titulo,
      descripcion: descripcion,
      idCategoria: idCategoria,
      ubicacion: ubicacion,
      latitud: latitud,
      longitud: longitud,
    ),
  );

  @override
  Future<Reporte> cancelarReporte(int id, {String? razon}) =>
      _accion(() => _interior.cancelarReporte(id, razon: razon));

  @override
  Future<Evidencia> subirEvidencia(
    int idReporte,
    Uint8List bytes,
    String nombreArchivo,
  ) => _accion(() => _interior.subirEvidencia(idReporte, bytes, nombreArchivo));

  @override
  Future<List<Evidencia>> listarEvidencias(int idReporte) => _consultar(
    'evidencias:$idReporte',
    () => _interior.listarEvidencias(idReporte),
    aJson: (l) => [for (final e in l) e.toJson()],
    deJson: (j) => _lista(j).map(Evidencia.desdeJson).toList(),
  );

  @override
  Future<List<Movimiento>> obtenerHistorial(int idReporte) => _consultar(
    'historial:$idReporte',
    () => _interior.obtenerHistorial(idReporte),
    aJson: (l) => [for (final m in l) m.toJson()],
    deJson: (j) => _lista(j).map(Movimiento.desdeJson).toList(),
  );

  @override
  Future<Reporte> asignarReporte(int id) =>
      _accion(() => _interior.asignarReporte(id));

  @override
  Future<Reporte> cambiarEstado(int id, int idEstado, {String? comentario}) =>
      _accion(
        () => _interior.cambiarEstado(id, idEstado, comentario: comentario),
      );

  @override
  Future<Movimiento> registrarAccion(int id, String descripcion) =>
      _accion(() => _interior.registrarAccion(id, descripcion));
}
