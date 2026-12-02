import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:waypoint/aplicacion.dart';
import 'package:waypoint/componentes/dock_flotante.dart';
import 'package:waypoint/componentes/encabezado_web.dart';
import 'package:waypoint/pantallas/detalle.dart';
import 'package:waypoint/servicios/repositorio_falso.dart';
import 'package:waypoint/servicios/sesion.dart';

void main() {
  // Simula la pantalla de un teléfono o de una computadora.
  void usarPantalla(WidgetTester tester, double ancho, double alto) {
    tester.view.physicalSize = Size(ancho, alto);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  // Abre la app y entra escribiendo el correo y la contraseña.
  Future<void> entrarCon(
    WidgetTester tester,
    String correo,
    String contrasena,
  ) async {
    // Sin movimiento: el logo no respira y pumpAndSettle puede terminar.
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    final sesion = Sesion(
      repositorio: RepositorioFalso(retraso: Duration.zero),
    );
    await tester.pumpWidget(AplicacionWaypoint(sesion: sesion));
    await tester.enterText(find.byType(TextFormField).at(0), correo);
    await tester.enterText(find.byType(TextFormField).at(1), contrasena);
    await tester.tap(find.text('Entrar'));
    await tester.pumpAndSettle();
  }

  Future<void> entrarComoUsuario(WidgetTester tester) =>
      entrarCon(tester, 'ana@ejemplo.com', 'contrasena123');

  Future<void> entrarComoOperador(WidgetTester tester) =>
      entrarCon(tester, 'operador@waypoint.local', 'Operador123!');

  testWidgets('el usuario ve Inicio, Reportes, Nuevo y Perfil', (tester) async {
    usarPantalla(tester, 390, 844);
    await entrarComoUsuario(tester);

    for (final nombre in ['Inicio', 'Reportes', 'Nuevo', 'Perfil']) {
      expect(find.text(nombre), findsOneWidget);
    }
    expect(find.text('Bandeja'), findsNothing);
  });

  testWidgets('con el teclado abierto el detalle usa todo el espacio', (
    tester,
  ) async {
    usarPantalla(tester, 390, 844);
    await entrarComoOperador(tester);
    await tester.tap(find.text('Bandeja'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Rampa rota en el edificio 1'));
    await tester.pumpAndSettle();

    // Sale el teclado, como al escribir la nota para el recorrido.
    tester.view.viewInsets = const FakeViewPadding(bottom: 336);
    addTearDown(tester.view.resetViewInsets);
    await tester.pumpAndSettle();

    // El alto del teclado se resta una sola vez: antes quedaba una franja.
    final detalle = find.descendant(
      of: find.byType(PantallaDetalle),
      matching: find.byType(CustomScrollView),
    );
    expect(tester.getSize(detalle).height, 844 - 336);
    expect(find.byType(DockFlotante), findsNothing);

    tester.view.resetViewInsets();
    await tester.pumpAndSettle();
    expect(find.byType(DockFlotante), findsOneWidget);
  });

  testWidgets('el operador ve la Bandeja en lugar de Nuevo', (tester) async {
    usarPantalla(tester, 390, 844);
    await entrarComoOperador(tester);

    expect(find.text('Bandeja'), findsOneWidget);
    expect(find.text('Nuevo'), findsNothing);
  });

  testWidgets('al tocar Reportes se ve el listado', (tester) async {
    usarPantalla(tester, 390, 844);
    await entrarComoUsuario(tester);

    await tester.tap(find.text('Reportes'));
    await tester.pumpAndSettle();

    expect(find.text('Mis reportes'), findsOneWidget);
  });

  testWidgets('Nuevo abre el formulario y se puede volver', (tester) async {
    usarPantalla(tester, 390, 844);
    await entrarComoUsuario(tester);

    await tester.tap(find.text('Nuevo'));
    await tester.pumpAndSettle();
    expect(find.text('¿Qué barrera encontraste?'), findsOneWidget);

    // Sin nada escrito se cierra sin preguntar.
    await tester.tap(find.byTooltip('Cerrar sin enviar'));
    await tester.pumpAndSettle();
    expect(find.text('Lo último'), findsOneWidget);
  });

  testWidgets('desde el listado se llega al detalle', (tester) async {
    usarPantalla(tester, 390, 844);
    await entrarComoUsuario(tester);

    await tester.tap(find.text('Reportes'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Elevador del edificio 3 sin servicio'));
    await tester.pumpAndSettle();

    expect(find.text('Recorrido'), findsOneWidget);
  });

  testWidgets('en el celular se usa el dock', (tester) async {
    usarPantalla(tester, 390, 844);
    await entrarComoUsuario(tester);

    expect(find.byType(DockFlotante), findsOneWidget);
    expect(find.byType(EncabezadoWeb), findsNothing);
  });

  testWidgets('en pantalla ancha se usa el encabezado', (tester) async {
    usarPantalla(tester, 1280, 800);
    await entrarComoUsuario(tester);

    expect(find.byType(EncabezadoWeb), findsOneWidget);
    expect(find.byType(DockFlotante), findsNothing);
  });

  testWidgets('el perfil muestra con quién se inició sesión', (tester) async {
    usarPantalla(tester, 390, 844);
    await entrarComoUsuario(tester);

    await tester.tap(find.text('Perfil'));
    await tester.pumpAndSettle();

    expect(find.text('Ana López'), findsOneWidget);
  });

  testWidgets('Cerrar sesión regresa al inicio de sesión', (tester) async {
    usarPantalla(tester, 390, 844);
    await entrarComoUsuario(tester);

    await tester.tap(find.text('Perfil'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cerrar sesión'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cerrar sesión').last);
    await tester.pumpAndSettle();

    expect(find.text('Entrar'), findsOneWidget);
  });
}
