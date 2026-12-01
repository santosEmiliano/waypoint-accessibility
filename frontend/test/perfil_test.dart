import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:waypoint/aplicacion.dart';
import 'package:waypoint/servicios/almacen_local.dart';
import 'package:waypoint/servicios/preferencias.dart';
import 'package:waypoint/servicios/repositorio_falso.dart';
import 'package:waypoint/servicios/sesion.dart';
import 'package:waypoint/tema/colores_waypoint.dart';

void main() {
  late AlmacenMemoria almacen;

  setUp(() => almacen = AlmacenMemoria());

  Sesion nuevaSesion() => Sesion(
    repositorio: RepositorioFalso(retraso: Duration.zero),
    almacen: almacen,
  );

  // Abre la app con la sesión ya iniciada y entra al perfil.
  Future<Sesion> abrirPerfil(
    WidgetTester tester, {
    String correo = 'ana@ejemplo.com',
    String contrasena = 'contrasena123',
    Sesion? sesion,
  }) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);

    final s = sesion ?? nuevaSesion();
    // El repositorio falso espera con un Timer, que aquí necesita tiempo real.
    await tester.runAsync(() => s.iniciarSesion(correo, contrasena));
    await tester.pumpWidget(AplicacionWaypoint(sesion: s));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Perfil'));
    await tester.pumpAndSettle();
    return s;
  }

  BuildContext contextoDelPerfil(WidgetTester tester) =>
      tester.element(find.text('Apariencia'));

  testWidgets('muestra los datos de la cuenta', (tester) async {
    await abrirPerfil(tester);

    expect(find.text('Ana López'), findsOneWidget);
    expect(find.text('ana@ejemplo.com'), findsOneWidget);
    expect(find.textContaining('Usuario · '), findsOneWidget);
    expect(find.textContaining('Con cuenta desde'), findsOneWidget);
  });

  testWidgets('el operador ve su rol', (tester) async {
    await abrirPerfil(
      tester,
      correo: 'operador@waypoint.local',
      contrasena: 'Operador123!',
    );

    expect(find.textContaining('Operador · '), findsOneWidget);
  });

  testWidgets('el tema oscuro se aplica y se guarda', (tester) async {
    await abrirPerfil(tester);
    expect(
      contextoDelPerfil(tester).colores.suelo,
      ColoresWaypoint.claro.suelo,
    );

    await tester.tap(find.text('Oscuro'));
    await tester.pumpAndSettle();

    expect(
      contextoDelPerfil(tester).colores.suelo,
      ColoresWaypoint.oscuro.suelo,
    );
    // Al volver a abrir la app sigue en oscuro.
    final otra = nuevaSesion();
    await otra.preferencias.cargar();
    expect(otra.preferencias.tema.value, ThemeMode.dark);
  });

  testWidgets('el texto más grande se aplica en toda la app', (tester) async {
    await abrirPerfil(tester);

    await tester.tap(find.text('Muy grande'));
    await tester.pumpAndSettle();

    final escala = MediaQuery.textScalerOf(contextoDelPerfil(tester));
    expect(escala.scale(10), closeTo(13, 0.01));

    // Las otras pantallas caben con el texto grande.
    for (final seccion in ['Inicio', 'Reportes', 'Perfil']) {
      await tester.tap(find.text(seccion));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: seccion);
    }
    final otra = nuevaSesion();
    await otra.preferencias.cargar();
    expect(otra.preferencias.tamanoTexto.value, TamanoTexto.muyGrande);
  });

  testWidgets('cerrar sesión pregunta antes y regresa al login', (
    tester,
  ) async {
    final sesion = await abrirPerfil(tester);
    await sesion.preferencias.cambiarTema(ThemeMode.dark);
    await tester.pumpAndSettle();

    // Con Cancelar no pasa nada.
    await tester.tap(find.text('Cerrar sesión'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancelar'));
    await tester.pumpAndSettle();
    expect(sesion.iniciada, isTrue);

    await tester.tap(find.text('Cerrar sesión'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text('Cerrar sesión'),
      ),
    );
    await tester.pumpAndSettle();

    expect(sesion.iniciada, isFalse);
    expect(find.text('Entrar'), findsOneWidget);
    // Las preferencias son del teléfono, no de la cuenta.
    expect(sesion.preferencias.tema.value, ThemeMode.dark);
  });

  test('si lo guardado no se entiende, se queda lo de siempre', () async {
    await almacen.guardar('preferencias', '{"tema": "morado"');
    final preferencias = Preferencias(almacen);
    await preferencias.cargar();

    expect(preferencias.tema.value, ThemeMode.system);
    expect(preferencias.tamanoTexto.value, TamanoTexto.normal);
  });
}
