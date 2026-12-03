/// Un registro que ya mandó su código al correo pero todavía no se confirma.
///
/// La cuenta se crea hasta que la persona escribe el código que le llegó.
class RegistroPendiente {
  const RegistroPendiente({
    required this.correo,
    required this.venceEnSegundos,
    required this.reenviarEnSegundos,
  });

  /// El correo al que se mandó el código.
  final String correo;

  /// Cuánto dura el código, desde que se mandó.
  final int venceEnSegundos;

  /// Cuánto falta para poder pedir otro código.
  final int reenviarEnSegundos;

  factory RegistroPendiente.desdeJson(Map<String, dynamic> m) {
    return RegistroPendiente(
      correo: m['correo_usuario'] as String,
      venceEnSegundos: m['vence_en_segundos'] as int,
      reenviarEnSegundos: m['reenviar_en_segundos'] as int,
    );
  }
}
