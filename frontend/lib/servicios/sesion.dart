import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../modelos/registro_pendiente.dart';
import '../modelos/usuario.dart';
import 'almacen_local.dart';
import 'config_api.dart';
import 'error_api.dart';
import 'preferencias.dart';
import 'repositorio_api.dart';
import 'repositorio_con_cache.dart';
import 'repositorio_falso.dart';
import 'repositorio_waypoint.dart';

/// Quién tiene la sesión abierta. Se crea una vez y se pasa a las pantallas
/// que la necesitan.
///
/// Con la API guarda la sesión en el teléfono para no pedir el login cada vez
/// que se abre la app, y guarda lo último consultado para mostrarlo si se va
/// la conexión.
class Sesion {
  /// Sin [repositorio] usa la API, o los datos de ejemplo si la app se
  /// compiló con `--dart-define=DATOS_FALSOS=true`. Sin [almacen] se guarda
  /// con shared_preferences: las preferencias siempre, y la sesión y la caché
  /// solo cuando se usa la API.
  factory Sesion({
    RepositorioWaypoint? repositorio,
    AlmacenLocal? almacen,
    Duration intervaloReintento = const Duration(seconds: 10),
  }) {
    final base =
        repositorio ??
        (ConfigApi.datosFalsos ? RepositorioFalso() : RepositorioApi());
    final enTelefono =
        almacen ?? (repositorio == null ? AlmacenPreferencias() : null);
    final sesionYCache =
        almacen ?? (base is RepositorioApi ? enTelefono : null);
    return Sesion._(
      base,
      sesionYCache,
      Preferencias(enTelefono),
      intervaloReintento,
    );
  }

  Sesion._(
    RepositorioWaypoint base,
    this._almacen,
    this.preferencias,
    this._intervaloReintento,
  ) : _api = base is RepositorioApi ? base : null {
    final almacen = _almacen;
    _cache = almacen == null
        ? null
        : RepositorioConCache(base, almacen, sinConexion: sinConexion);
    repositorio = _cache ?? base;
    _api?.alVencerSesion = _alVencer;
    sinConexion.addListener(_alCambiarConexion);
  }

  late final RepositorioWaypoint repositorio;

  /// El tema y el tamaño del texto. No se borran al cerrar sesión.
  final Preferencias preferencias;

  final RepositorioApi? _api;
  final AlmacenLocal? _almacen;
  late final RepositorioConCache? _cache;
  final Duration _intervaloReintento;

  static const _claveSesion = 'sesion';

  Usuario? usuario;

  bool get iniciada => usuario != null;

  /// Cambia cada vez que se crea, edita o cancela un reporte. Inicio y el
  /// listado lo escuchan para volver a pedir sus datos.
  final cambiosReportes = ValueNotifier<int>(0);

  void avisarCambio() => cambiosReportes.value++;

  /// Cambia cuando la API responde que el token ya no sirve. El armazón lo
  /// escucha para regresar al inicio de sesión.
  final sesionVencida = ValueNotifier<int>(0);

  /// true mientras no se puede llegar al servidor. Las pantallas muestran lo
  /// último guardado y el armazón pone el aviso arriba.
  final sinConexion = ValueNotifier<bool>(false);

  // Mientras no hay conexión se pregunta al servidor cada cierto tiempo.
  Timer? _reintento;

  // Entrar y salir

  Future<void> iniciarSesion(String correo, String contrasena) async {
    await _entrar(await repositorio.iniciarSesion(correo, contrasena));
  }

  /// Empieza el registro. La cuenta no se crea todavía: se manda un código al
  /// correo y la sesión se abre con [verificarCorreo].
  Future<RegistroPendiente> registrar(
    String nombre,
    String correo,
    String contrasena,
  ) => repositorio.registrar(nombre, correo, contrasena);

  /// Crea la cuenta con el código del correo y abre la sesión.
  Future<void> verificarCorreo(String correo, String codigo) async {
    await _entrar(await repositorio.verificarCorreo(correo, codigo));
  }

  Future<RegistroPendiente> reenviarCodigo(String correo) =>
      repositorio.reenviarCodigo(correo);

  Future<void> _entrar(Acceso acceso) async {
    usuario = acceso.usuario;
    _cache?.idUsuario = acceso.usuario.id;
    await _guardarSesion();
    unawaited(_precargarCatalogos());
  }

  // Guarda las categorías y los estados nada más entrar. El formulario de un
  // reporte nuevo los necesita para abrirse, y si solo se guardaran al abrirlo
  // con conexión, sin red no habría forma de llenarlo.
  Future<void> _precargarCatalogos() async {
    if (_cache == null || usuario == null) return;
    try {
      await Future.wait([
        repositorio.listarCategorias(),
        repositorio.listarEstados(),
      ]);
    } on ErrorApi {
      // Si no se pudo, se piden cuando hagan falta.
    }
  }

  /// Cierra la sesión. En la app se cierra siempre, aunque el servidor no
  /// responda.
  Future<void> cerrar() async {
    try {
      await repositorio.cerrarSesion();
    } on ErrorApi {
      // Sin conexión el token sigue vivo en el servidor hasta que venza, pero
      // en el teléfono ya se olvidó.
    } finally {
      await _olvidar();
    }
  }

  void _alVencer() {
    if (usuario == null) return;
    unawaited(_olvidar());
    sesionVencida.value++;
  }

  // Borra la sesión y la caché del usuario del teléfono.
  Future<void> _olvidar() async {
    final id = usuario?.id;
    usuario = null;
    _api?.token = null;
    _cache?.idUsuario = null;
    sinConexion.value = false;
    try {
      await _almacen?.borrar(_claveSesion);
      if (id != null) await _cache?.borrarCache(id);
    } catch (_) {}
  }

  // La sesión guardada

  Future<void> _guardarSesion() async {
    final api = _api;
    final almacen = _almacen;
    final usuario = this.usuario;
    if (api == null || almacen == null || usuario == null) return;
    try {
      await almacen.guardar(
        _claveSesion,
        jsonEncode({'token': api.token, 'usuario': usuario.toJson()}),
      );
    } catch (_) {
      // Si no se pudo guardar, la próxima vez se pide el login.
    }
  }

  /// Recupera la sesión que quedó guardada. Regresa true si había una, y
  /// entonces la app abre directo, aunque no haya conexión.
  Future<bool> restaurar() async {
    final api = _api;
    final almacen = _almacen;
    if (api == null || almacen == null) return false;
    try {
      final texto = await almacen.leer(_claveSesion);
      if (texto == null) return false;
      final datos = jsonDecode(texto) as Map<String, dynamic>;
      api.token = datos['token'] as String;
      usuario = Usuario.desdeJson(datos['usuario'] as Map<String, dynamic>);
      _cache?.idUsuario = usuario!.id;
    } catch (_) {
      // Si algo raro quedó guardado se pide el login otra vez.
      await _olvidar();
      return false;
    }
    // Se confirma con el servidor sin hacer esperar a la persona.
    unawaited(_confirmarUsuario().then((_) => _precargarCatalogos()));
    return true;
  }

  // Si el token ya no sirve, la API responde NO_AUTENTICADO y _alVencer
  // regresa al login. Sin conexión se sigue con lo guardado.
  Future<void> _confirmarUsuario() async {
    try {
      final actual = await repositorio.obtenerUsuario();
      if (usuario?.id != actual.id) return;
      usuario = actual;
      await _guardarSesion();
    } on ErrorApi {
      // Ya lo manejaron _alVencer o el aviso de sin conexión.
    }
  }

  // Sin conexión

  void _alCambiarConexion() {
    if (sinConexion.value) {
      _reintento ??= Timer.periodic(
        _intervaloReintento,
        (_) => reintentarConexion(),
      );
    } else {
      _reintento?.cancel();
      _reintento = null;
    }
  }

  /// Pregunta si el servidor ya responde. Si volvió, las pantallas vuelven a
  /// pedir sus datos. Regresa true si hay conexión.
  Future<bool> reintentarConexion() async {
    final estabaSinConexion = sinConexion.value;
    try {
      await repositorio.comprobarServidor();
    } on ErrorApi {
      return false;
    }
    if (estabaSinConexion) avisarCambio();
    return true;
  }

  /// Detiene el reintento. Solo hace falta en las pruebas.
  void dispose() {
    _reintento?.cancel();
    _reintento = null;
  }
}
