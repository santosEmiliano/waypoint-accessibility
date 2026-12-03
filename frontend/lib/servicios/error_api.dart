// Error que devuelve la API (o que pasa al intentar realizar una petición a ella).
class ErrorApi implements Exception {
  // Código fijo en mayúsculas, por ejemplo "REPORTE_YA_ASIGNADO".
  final String codigo;

  // Texto listo para mostrarle al usuario.
  final String mensaje;

  // Solo en VALIDACION: el problema de cada campo del formulario.
  final Map<String, String> campos;

  // Solo en CODIGO_INCORRECTO: cuántos intentos le quedan a la persona.
  final int? intentosRestantes;

  // En los 429: cuántos segundos faltan para volver a intentar. Viene en el
  // encabezado Retry-After, que un navegador no siempre deja leer.
  final int? reintentarEnSegundos;

  const ErrorApi({
    required this.codigo,
    required this.mensaje,
    this.campos = const {},
    this.intentosRestantes,
    this.reintentarEnSegundos,
  });

  // Cuando no hay internet o el servidor no responde.
  const ErrorApi.sinConexion()
    : codigo = 'SIN_CONEXION',
      mensaje = 'No se pudo conectar con el servidor',
      campos = const {},
      intentosRestantes = null,
      reintentarEnSegundos = null;

  bool get esSinConexion => codigo == 'SIN_CONEXION';

  // Con esto la app debe regresar al inicio de sesión.
  bool get esSesionVencida => codigo == 'NO_AUTENTICADO';

  // El código que llegó al correo no coincide.
  bool get esCodigoIncorrecto => codigo == 'CODIGO_INCORRECTO';

  // El código venció, ya se usó o ya no hay un registro pendiente. La app
  // regresa al registro.
  bool get esCodigoVencido => codigo == 'CODIGO_VENCIDO';

  // Se pidieron demasiados códigos seguidos.
  bool get esDemasiadosCodigos => codigo == 'DEMASIADOS_CODIGOS';

  // El mismo error, con los segundos que dijo el encabezado Retry-After.
  ErrorApi conEspera(int segundos) => ErrorApi(
    codigo: codigo,
    mensaje: mensaje,
    campos: campos,
    intentosRestantes: intentosRestantes,
    reintentarEnSegundos: segundos,
  );

  // La API responde { "error": { "codigo", "mensaje", "campos"?, "intentos_restantes"? } }
  factory ErrorApi.desdeJson(Map<String, dynamic> m) {
    final error = m['error'] as Map<String, dynamic>;
    final campos = error['campos'] as Map<String, dynamic>?;
    return ErrorApi(
      codigo: error['codigo'] as String,
      mensaje: error['mensaje'] as String,
      campos: campos?.map((k, v) => MapEntry(k, v as String)) ?? const {},
      intentosRestantes: error['intentos_restantes'] as int?,
    );
  }

  @override
  String toString() => '$codigo: $mensaje';
}
