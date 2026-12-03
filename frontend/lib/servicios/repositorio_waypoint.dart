import 'dart:typed_data';

import '../modelos/categoria.dart';
import '../modelos/estado.dart';
import '../modelos/evidencia.dart';
import '../modelos/movimiento.dart';
import '../modelos/registro_pendiente.dart';
import '../modelos/reporte.dart';
import '../modelos/usuario.dart';

/// Cómo se ordenan los reportes, siempre del más nuevo al más viejo.
enum OrdenReportes {
  /// Por la fecha en que se crearon.
  creacion,

  /// Por la fecha de su último cambio.
  actualizacion,
}

/// Lo que devuelven el inicio de sesión y la confirmación del correo.
class Acceso {
  final Usuario usuario;
  final String token;

  const Acceso({required this.usuario, required this.token});
}

/// Todo lo que la app le puede pedir al servidor.
/// Cualquier fallo se lanza como un ErrorApi.
abstract class RepositorioWaypoint {
  /// Pregunta si el servidor responde. Lanza ErrorApi.sinConexion si no.
  /// Sirve para saber cuándo volvió la conexión.
  Future<void> comprobarServidor();

  // Sesión

  Future<Acceso> iniciarSesion(String correo, String contrasena);

  /// Empieza el registro. La cuenta todavía no se crea: se manda un código al
  /// correo y se crea al confirmarlo con [verificarCorreo].
  Future<RegistroPendiente> registrar(
    String nombre,
    String correo,
    String contrasena,
  );

  /// Crea la cuenta con el código que llegó al correo y deja la sesión abierta.
  Future<Acceso> verificarCorreo(String correo, String codigo);

  /// Manda otro código a un registro que sigue pendiente.
  Future<RegistroPendiente> reenviarCodigo(String correo);

  Future<Usuario> obtenerUsuario();

  Future<void> cerrarSesion();

  // Catálogos

  Future<List<Categoria>> listarCategorias();

  Future<List<Estado>> listarEstados();

  // Reportes

  Future<Reporte> crearReporte({
    required String titulo,
    required String descripcion,
    required int idCategoria,
    required String ubicacion,
    double? latitud,
    double? longitud,
  });

  /// En este endpoint el usuario recibe solo los suyos y el operador recibe todos.
  ///
  /// Los datos vienen por páginas, [limite] dice cuántos traer y [desde] cuántos saltarse.
  /// Sin [limite] trae todos los que cumplan los filtros.
  Future<List<Reporte>> listarReportes({
    int? idEstado,
    int? idCategoria,
    String? texto,
    bool cancelados = false,
    int? limite,
    int desde = 0,
    OrdenReportes orden = OrdenReportes.creacion,
  });

  /// Cuántos reportes hay en cada estado (clave: id del estado), con los
  /// mismos filtros que [listarReportes]. Sirve para mostrar los conteos sin
  /// traer todos los reportes. Los estados sin reportes vienen en 0.
  Future<Map<int, int>> resumenReportes({int? idCategoria, String? texto});

  Future<Reporte> obtenerReporte(int id);

  Future<Reporte> editarReporte(
    int id, {
    required String titulo,
    required String descripcion,
    required int idCategoria,
    required String ubicacion,
    double? latitud,
    double? longitud,
  });

  Future<Reporte> cancelarReporte(int id, {String? razon});

  // Evidencias e historial

  /// Recibe los bytes de la foto y no su ruta, porque en web no hay rutas de archivo.
  Future<Evidencia> subirEvidencia(
    int idReporte,
    Uint8List bytes,
    String nombreArchivo,
  );

  Future<List<Evidencia>> listarEvidencias(int idReporte);

  Future<List<Movimiento>> obtenerHistorial(int idReporte);

  // Solo el operador

  Future<Reporte> asignarReporte(int id);

  /// Se manda el estado al que se quiere pasar, no "el siguiente".
  Future<Reporte> cambiarEstado(int id, int idEstado, {String? comentario});

  Future<Movimiento> registrarAccion(int id, String descripcion);
}
