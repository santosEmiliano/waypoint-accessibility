import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:waypoint/aplicacion.dart';
import 'package:waypoint/pantallas/inicio_sesion.dart';
import 'package:waypoint/pantallas/registro.dart';

void main() {
  BuildContext contexto(WidgetTester tester) =>
      tester.element(find.byType(Scaffold).first);

  // "Reducir movimiento" de iOS: Flutter lo manda por reduceMotion y no por
  // disableAnimations, que es el "Quitar animaciones" de Android.
  void reducirMovimientoDeIOS(WidgetTester tester) {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(reduceMotion: true);
  }

  setUp(() {});

  testWidgets('sin pedir menos movimiento, el logo respira', (tester) async {
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await tester.pumpWidget(const AplicacionWaypoint());
    await tester.pump(const Duration(milliseconds: 100));

    expect(MediaQuery.disableAnimationsOf(contexto(tester)), isFalse);
    expect(tester.hasRunningAnimations, isTrue);
  });

  testWidgets('con "Reducir movimiento" de iOS el logo se queda quieto', (
    tester,
  ) async {
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    reducirMovimientoDeIOS(tester);
    await tester.pumpWidget(const AplicacionWaypoint());
    await tester.pump(const Duration(milliseconds: 100));

    expect(MediaQuery.disableAnimationsOf(contexto(tester)), isTrue);
    expect(tester.hasRunningAnimations, isFalse);
  });

  testWidgets('se aplica aunque se active con la app ya abierta', (
    tester,
  ) async {
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await tester.pumpWidget(const AplicacionWaypoint());
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.hasRunningAnimations, isTrue);

    reducirMovimientoDeIOS(tester);
    // pumpAndSettle solo termina si ya no queda ninguna animación repitiéndose.
    await tester.pumpAndSettle();

    expect(MediaQuery.disableAnimationsOf(contexto(tester)), isTrue);
    expect(tester.hasRunningAnimations, isFalse);
  });

  testWidgets('cambiar entre entrar y crear cuenta es inmediato', (
    tester,
  ) async {
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    reducirMovimientoDeIOS(tester);
    await tester.pumpWidget(const AplicacionWaypoint());
    await tester.pump();

    await tester.tap(find.text('Crea tu cuenta'));
    await tester.pump();

    expect(find.byType(FormularioRegistro), findsOneWidget);
    expect(find.byType(FormularioInicioSesion), findsNothing);
  });

  testWidgets('las pantallas no se deslizan, aparecen con un desvanecido', (
    tester,
  ) async {
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await tester.pumpWidget(const AplicacionWaypoint());
    final normal = Theme.of(contexto(tester)).pageTransitionsTheme;
    expect(
      normal.builders[TargetPlatform.iOS],
      isA<CupertinoPageTransitionsBuilder>(),
    );

    reducirMovimientoDeIOS(tester);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    final reducido = Theme.of(contexto(tester)).pageTransitionsTheme;
    for (final plataforma in TargetPlatform.values) {
      expect(
        reducido.builders[plataforma],
        isNot(isA<CupertinoPageTransitionsBuilder>()),
        reason: '$plataforma',
      );
    }
  });
}
