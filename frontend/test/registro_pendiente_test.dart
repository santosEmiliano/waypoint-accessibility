import 'package:flutter_test/flutter_test.dart';

import 'package:waypoint/modelos/registro_pendiente.dart';
import 'package:waypoint/servicios/error_api.dart';

void main() {
  test('el registro pendiente se lee de lo que responde la API', () {
    final pendiente = RegistroPendiente.desdeJson({
      'mensaje': 'Te mandamos un código a tu correo',
      'correo_usuario': 'ana@ejemplo.com',
      'vence_en_segundos': 600,
      'reenviar_en_segundos': 60,
    });

    expect(pendiente.correo, 'ana@ejemplo.com');
    expect(pendiente.venceEnSegundos, 600);
    expect(pendiente.reenviarEnSegundos, 60);
  });

  test('un código incorrecto trae los intentos que quedan', () {
    final error = ErrorApi.desdeJson({
      'error': {
        'codigo': 'CODIGO_INCORRECTO',
        'mensaje': 'El código no es correcto',
        'intentos_restantes': 4,
      },
    });

    expect(error.esCodigoIncorrecto, isTrue);
    expect(error.intentosRestantes, 4);
    expect(error.reintentarEnSegundos, isNull);
  });

  test('los errores del código se reconocen por su clave', () {
    ErrorApi con(String codigo) => ErrorApi(codigo: codigo, mensaje: 'x');

    expect(con('CODIGO_VENCIDO').esCodigoVencido, isTrue);
    expect(con('DEMASIADOS_CODIGOS').esDemasiadosCodigos, isTrue);
    expect(con('CODIGO_VENCIDO').esCodigoIncorrecto, isFalse);
  });

  test('conEspera guarda los segundos y conserva lo demás', () {
    const original = ErrorApi(
      codigo: 'DEMASIADOS_CODIGOS',
      mensaje: 'Espera un momento',
    );

    final conSegundos = original.conEspera(42);

    expect(conSegundos.reintentarEnSegundos, 42);
    expect(conSegundos.codigo, 'DEMASIADOS_CODIGOS');
    expect(conSegundos.mensaje, 'Espera un momento');
  });
}
