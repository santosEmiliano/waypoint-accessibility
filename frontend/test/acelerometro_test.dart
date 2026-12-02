import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:waypoint/pantallas/armazon.dart';
import 'package:waypoint/servicios/detector_sacudida.dart';
import 'package:waypoint/servicios/repositorio_falso.dart';
import 'package:waypoint/servicios/sesion.dart';
import 'package:waypoint/tema/tema_waypoint.dart';

import 'ayudas/dispositivo_falso.dart';

void main() {
  group('DetectorDeSacudida', () {
    final inicio = DateTime(2026, 12, 2, 10);
    DateTime en(int ms) => inicio.add(Duration(milliseconds: ms));

    test('varios golpes fuertes seguidos son una sacudida', () {
      final detector = DetectorDeSacudida();
      expect(detector.registrar(15, 0, 0, en(0)), isFalse);
      expect(detector.registrar(0, 18, 0, en(200)), isFalse);
      expect(detector.registrar(0, 0, 20, en(400)), isTrue);
    });

    test('un solo golpe, como un tropiezo, no cuenta', () {
      final detector = DetectorDeSacudida();
      expect(detector.registrar(30, 0, 0, en(0)), isFalse);
      expect(detector.registrar(1, 1, 1, en(300)), isFalse);
    });

    test('caminar con el teléfono en la mano no cuenta', () {
      final detector = DetectorDeSacudida();
      for (var i = 0; i < 100; i++) {
        expect(detector.registrar(2, 3, 1, en(i * 20)), isFalse);
      }
    });

    test('una sola lectura larga no se cuenta varias veces', () {
      final detector = DetectorDeSacudida();
      // Un mismo golpe da varias lecturas fuertes en pocos milisegundos.
      for (var i = 0; i < 5; i++) {
        expect(detector.registrar(20, 0, 0, en(i * 20)), isFalse);
      }
    });

    test('los golpes muy separados no suman', () {
      final detector = DetectorDeSacudida();
      expect(detector.registrar(20, 0, 0, en(0)), isFalse);
      expect(detector.registrar(20, 0, 0, en(1000)), isFalse);
      expect(detector.registrar(20, 0, 0, en(2000)), isFalse);
    });

    test('después de una sacudida espera antes de contar otra', () {
      final detector = DetectorDeSacudida();
      detector.registrar(20, 0, 0, en(0));
      detector.registrar(20, 0, 0, en(200));
      expect(detector.registrar(20, 0, 0, en(400)), isTrue);

      // Sigue moviéndose: no avisa otra vez durante la pausa.
      expect(detector.registrar(20, 0, 0, en(600)), isFalse);
      expect(detector.registrar(20, 0, 0, en(800)), isFalse);
      expect(detector.registrar(20, 0, 0, en(1000)), isFalse);

      // Pasada la pausa, una nueva sacudida sí cuenta.
      expect(detector.registrar(20, 0, 0, en(3000)), isFalse);
      expect(detector.registrar(20, 0, 0, en(3200)), isFalse);
      expect(detector.registrar(20, 0, 0, en(3400)), isTrue);
    });
  });

  group('actualizar', () {
    late Sesion sesion;
    late DispositivoFalso dispositivo;

    setUp(() async {
      sesion = Sesion(repositorio: RepositorioFalso(retraso: Duration.zero));
      dispositivo = DispositivoFalso();
    });

    Future<void> abrir(WidgetTester tester, {double ancho = 390}) async {
      tester.view.physicalSize = Size(ancho, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      await tester.runAsync(
        () => sesion.iniciarSesion('ana@ejemplo.com', 'contrasena123'),
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: TemaWaypoint.claro,
          home: Armazon(sesion: sesion, dispositivo: dispositivo),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('agitar el teléfono actualiza las pantallas', (tester) async {
      await abrir(tester);
      expect(sesion.cambiosReportes.value, 0);

      dispositivo.agitar();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(sesion.cambiosReportes.value, 1);
      expect(find.text('Actualizando…'), findsOneWidget);
      await tester.pumpAndSettle();
    });

    testWidgets('con el formulario abierto no actualiza', (tester) async {
      await abrir(tester);
      await tester.tap(find.text('Nuevo'));
      await tester.pumpAndSettle();
      expect(find.text('¿Qué barrera encontraste?'), findsOneWidget);

      dispositivo.agitar();
      await tester.pump();

      expect(sesion.cambiosReportes.value, 0);
    });

    testWidgets('en pantalla ancha el botón Actualizar hace lo mismo', (
      tester,
    ) async {
      await abrir(tester, ancho: 1280);

      await tester.tap(find.byTooltip('Actualizar'));
      await tester.pump();

      expect(sesion.cambiosReportes.value, 1);
      expect(find.text('Actualizando…'), findsOneWidget);
      await tester.pumpAndSettle();
    });

    testWidgets('en el celular no hay botón Actualizar', (tester) async {
      await abrir(tester);
      expect(find.byTooltip('Actualizar'), findsNothing);
    });
  });
}
