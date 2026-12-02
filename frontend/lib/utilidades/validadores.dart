// Validaciones de los formularios. Siguen las reglas del contrato de la API.
// Cada una devuelve el mensaje de error, o null si el texto está bien.

String? validarCorreo(String? texto) {
  final correo = texto?.trim() ?? '';
  if (correo.isEmpty) return 'Escribe tu correo';
  if (correo.length > 200) return 'El correo es demasiado largo';
  if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(correo)) {
    return 'Escribe un correo válido';
  }
  return null;
}

/// Para iniciar sesión, por el momento solo se pide que no esté vacía.
String? validarContrasenaEscrita(String? texto) {
  if (texto == null || texto.isEmpty) return 'Escribe tu contraseña';
  return null;
}

/// Para crear una cuenta se piden al menos 8 caracteres.
String? validarContrasenaNueva(String? texto) {
  if (texto == null || texto.isEmpty) return 'Escribe una contraseña';
  if (texto.length < 8) return 'Usa al menos 8 caracteres';
  return null;
}

String? validarNombre(String? texto) {
  final nombre = texto?.trim() ?? '';
  if (nombre.isEmpty) return 'Escribe tu nombre';
  if (nombre.length > 100) return 'El nombre es demasiado largo';
  return null;
}

// Del reporte. Los límites son los del contrato de la API.

String? _validarTexto(
  String? texto, {
  required String siFalta,
  required int maximo,
}) {
  final limpio = texto?.trim() ?? '';
  if (limpio.isEmpty) return siFalta;
  if (limpio.length > maximo) return 'Usa máximo $maximo caracteres';
  return null;
}

String? validarTitulo(String? texto) =>
    _validarTexto(texto, siFalta: 'Escribe un título corto', maximo: 200);

String? validarDescripcion(String? texto) =>
    _validarTexto(texto, siFalta: 'Describe el problema', maximo: 2000);

/// La referencia del lugar es obligatoria aunque haya GPS, es lo que se usa
/// si no se pudo tomar la ubicación.
String? validarReferencia(String? texto) => _validarTexto(
  texto,
  siFalta: 'Escribe una referencia del lugar',
  maximo: 255,
);

/// La razón para cancelar es opcional.
String? validarRazonCancelacion(String? texto) {
  if ((texto?.trim().length ?? 0) > 2000) return 'Usa máximo 2000 caracteres';
  return null;
}

/// La nota del operador para el recorrido.
String? validarNota(String? texto) => _validarTexto(
  texto,
  siFalta: 'Escribe qué hiciste o qué sigue',
  maximo: 2000,
);
