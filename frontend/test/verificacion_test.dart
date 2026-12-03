import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:waypoint/aplicacion.dart';
import 'package:waypoint/componentes/dock_flotante.dart';
import 'package:waypoint/modelos/registro_pendiente.dart';
import 'package:waypoint/servicios/error_api.dart';
import 'package:waypoint/servicios/repositorio_falso.dart';
import 'package:waypoint/servicios/repositorio_waypoint.dart';
import 'package:waypoint/servicios/sesion.dart';

/// Un repositorio que falla justo donde se necesita.
class _RepositorioConFallas extends RepositorioFalso {
  _RepositorioConFallas({this.alReenviar, this.alVerificar})
    : super(retraso: Duration.zero);

  final ErrorApi? alReenviar;
  final ErrorApi? alVerificar;

  @override
  Future<RegistroPendiente> reenviarCodigo(String correo) async {
    if (alReenviar case final error?) throw error;
    return super.reenviarCodigo(correo);
  }

  @override
  Future<Acceso> verificarCorreo(String correo, String codigo) async {
    if (alVerificar case final error?) throw error;
    return super.verificarCorreo(correo, codigo);
  }
}

void main() {
  // Abre la app, llena el registro y llega a la pantalla del código.
  Future<void> abrirVerificacion(
    WidgetTester tester, {
    RepositorioFalso? repositorio,
  }) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);

    final sesion = Sesion(
      repositorio: repositorio ?? RepositorioFalso(retraso: Duration.zero),
    );
    await tester.pumpWidget(AplicacionWaypoint(sesion: sesion));
    await tester.tap(find.text('Crea tu cuenta'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).at(0), 'Marta Ruiz');
    await tester.enterText(
      find.byType(TextFormField).at(1),
      'marta@ejemplo.com',
    );
    await tester.enterText(find.byType(TextFormField).at(2), 'contrasena123');
    await tester.tap(find.text('Crear cuenta'));
    // Con pumpAndSettle correría de golpe todo el minuto de espera.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.text('Revisa tu correo'), findsOneWidget);
  }

  Future<void> escribirCodigo(WidgetTester tester, String codigo) async {
    await tester.enterText(find.byType(TextField), codigo);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
  }

  testWidgets('explica a dónde se mandó el código y cuánto dura', (
    tester,
  ) async {
    await abrirVerificacion(tester);

    expect(
      find.textContaining('Te mandamos un código de 6 dígitos a'),
      findsOneWidget,
    );
    expect(find.textContaining('marta@ejemplo.com'), findsOneWidget);
    expect(find.textContaining('Vence en 10 minutos'), findsOneWidget);
    expect(
      find.text('Si no lo ves, revisa la carpeta de spam.'),
      findsOneWidget,
    );
  });

  testWidgets('un código incorrecto dice cuántos intentos quedan', (
    tester,
  ) async {
    await abrirVerificacion(tester);

    await escribirCodigo(tester, '000000');

    expect(
      find.text('El código no es correcto. Te quedan 4 intentos.'),
      findsOneWidget,
    );
    // Sigue en la misma pantalla y el campo queda limpio para volver a probar.
    expect(find.text('Revisa tu correo'), findsOneWidget);
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      '',
    );
    expect(find.byType(DockFlotante), findsNothing);
  });

  testWidgets('con el último intento dice que solo queda uno', (tester) async {
    await abrirVerificacion(tester);

    for (var i = 0; i < 4; i++) {
      await escribirCodigo(tester, '000000');
    }

    expect(
      find.text('El código no es correcto. Te queda 1 intento.'),
      findsOneWidget,
    );
  });

  testWidgets('al agotar los intentos regresa al registro con un aviso', (
    tester,
  ) async {
    await abrirVerificacion(tester);

    for (var i = 0; i < 5; i++) {
      await escribirCodigo(tester, '000000');
    }

    expect(
      find.text('El código venció. Crea tu cuenta otra vez.'),
      findsOneWidget,
    );
    expect(find.text('Revisa tu correo'), findsNothing);
    expect(find.text('Crear cuenta'), findsOneWidget);
  });

  testWidgets('Verificar espera a que estén los 6 dígitos', (tester) async {
    await abrirVerificacion(tester);

    await escribirCodigo(tester, '12345');

    final boton = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, 'Verificar'),
    );
    expect(boton.onPressed, isNull);
  });

  group('reenviar el código', () {
    testWidgets('espera un minuto y luego deja pedir otro', (tester) async {
      await abrirVerificacion(tester);

      expect(find.text('Puedes pedir otro en 60 s'), findsOneWidget);
      expect(find.text('Reenviar código'), findsNothing);

      await tester.pump(const Duration(seconds: 25));
      expect(find.text('Puedes pedir otro en 35 s'), findsOneWidget);

      await tester.pump(const Duration(seconds: 35));
      expect(find.text('Reenviar código'), findsOneWidget);

      await tester.tap(find.text('Reenviar código'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.text('Te mandamos otro código.'), findsOneWidget);
      // Y la espera empieza otra vez.
      expect(find.text('Puedes pedir otro en 60 s'), findsOneWidget);
    });

    testWidgets('si piden muchos, muestra los minutos que faltan', (
      tester,
    ) async {
      await abrirVerificacion(
        tester,
        repositorio: _RepositorioConFallas(
          alReenviar: const ErrorApi(
            codigo: 'DEMASIADOS_CODIGOS',
            mensaje: 'Ya pediste muchos códigos. Intenta más tarde.',
            reintentarEnSegundos: 150,
          ),
        ),
      );

      await tester.pump(const Duration(seconds: 60));
      await tester.tap(find.text('Reenviar código'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(
        find.text('Ya pediste muchos códigos. Intenta más tarde.'),
        findsOneWidget,
      );
      expect(find.text('Puedes pedir otro en 3 min'), findsOneWidget);
    });

    testWidgets('sin el encabezado de espera usa un minuto', (tester) async {
      await abrirVerificacion(
        tester,
        repositorio: _RepositorioConFallas(
          alReenviar: const ErrorApi(
            codigo: 'DEMASIADOS_CODIGOS',
            mensaje: 'Espera un momento.',
          ),
        ),
      );

      await tester.pump(const Duration(seconds: 60));
      await tester.tap(find.text('Reenviar código'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.text('Puedes pedir otro en 60 s'), findsOneWidget);
    });
  });

  testWidgets('Cambiar correo regresa al registro sin perder lo escrito', (
    tester,
  ) async {
    await abrirVerificacion(tester);

    await tester.tap(find.text('Cambiar correo'));
    await tester.pumpAndSettle();

    expect(find.text('Crear cuenta'), findsOneWidget);
    expect(find.text('Marta Ruiz'), findsOneWidget);
    expect(find.text('marta@ejemplo.com'), findsOneWidget);
    // La contraseña no se guarda: hay que escribirla otra vez.
    expect(find.text('contrasena123'), findsNothing);
  });

  testWidgets('sin conexión lo dice y deja volver a intentar', (tester) async {
    await abrirVerificacion(
      tester,
      repositorio: _RepositorioConFallas(
        alVerificar: const ErrorApi.sinConexion(),
      ),
    );

    await escribirCodigo(tester, '123456');

    expect(find.text('No se pudo conectar con el servidor'), findsOneWidget);
    expect(find.text('Revisa tu correo'), findsOneWidget);
  });
}
