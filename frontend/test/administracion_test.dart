import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:waypoint/componentes/campo_waypoint.dart';
import 'package:waypoint/pantallas/administracion.dart';
import 'package:waypoint/pantallas/detalle.dart';
import 'package:waypoint/servicios/sesion.dart';
import 'package:waypoint/tema/tema_waypoint.dart';

import 'ayudas/dispositivo_falso.dart';
import 'ayudas/repositorio_prueba.dart';

void main() {
  late Sesion sesion;

  Future<void> preparar(
    WidgetTester tester, {
    String correo = 'operador@waypoint.local',
    String contrasena = 'Operador123!',
  }) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);

    sesion = Sesion(repositorio: RepositorioPrueba());
    await tester.runAsync(() => sesion.iniciarSesion(correo, contrasena));
  }

  Future<void> abrirBandeja(WidgetTester tester) async {
    await preparar(tester);
    await tester.pumpWidget(
      MaterialApp(
        theme: TemaWaypoint.claro,
        home: PantallaAdministracion(sesion: sesion),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> abrirDetalle(
    WidgetTester tester,
    int id, {
    String correo = 'operador@waypoint.local',
    String contrasena = 'Operador123!',
  }) async {
    await preparar(tester, correo: correo, contrasena: contrasena);
    await tester.pumpWidget(
      MaterialApp(
        theme: TemaWaypoint.claro,
        home: PantallaDetalle(
          sesion: sesion,
          idReporte: id,
          dispositivo: DispositivoFalso(),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tocar(WidgetTester tester, Finder boton) async {
    await tester.scrollUntilVisible(
      boton,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(boton);
    await tester.pumpAndSettle();
  }

  // El botón con ese texto, para revisar si está habilitado.
  ButtonStyleButton boton(WidgetTester tester, String texto) =>
      tester.widget<ButtonStyleButton>(
        find.ancestor(
          of: find.text(texto),
          matching: find.byWidgetPredicate((w) => w is ButtonStyleButton),
        ),
      );

  group('bandeja', () {
    testWidgets('separa lo asignado de lo que falta por tomar', (tester) async {
      await abrirBandeja(tester);

      expect(find.text('Bandeja'), findsOneWidget);
      expect(find.bySemanticsLabel('Asignados a ti, 2'), findsOneWidget);
      expect(find.bySemanticsLabel('Por tomar, 1'), findsOneWidget);

      // El 1 y el 4 son del operador, el 2 no lo tiene nadie.
      final asignados = tester.getTopLeft(find.text('Asignados a ti')).dy;
      final porTomar = tester.getTopLeft(find.text('Por tomar')).dy;
      double y(String titulo) => tester.getTopLeft(find.text(titulo)).dy;
      expect(
        y('Rampa rota en el edificio 1'),
        inExclusiveRange(asignados, porTomar),
      );
      expect(
        y('Falta guía podotáctil en el pasillo principal'),
        inExclusiveRange(asignados, porTomar),
      );
      expect(y('Elevador del edificio 3 sin servicio'), greaterThan(porTomar));

      // Ni el resuelto ni el cancelado tienen nada pendiente.
      expect(
        find.text('Banqueta sin rampa frente a la biblioteca'),
        findsNothing,
      );
      expect(find.text('Baño sin barra de apoyo'), findsNothing);
    });

    testWidgets('al tocar un reporte abre su detalle', (tester) async {
      await abrirBandeja(tester);
      await tester.tap(find.text('Elevador del edificio 3 sin servicio'));
      await tester.pumpAndSettle();

      expect(find.text('Reporte 2'), findsOneWidget);
      expect(find.text('Nadie lo ha tomado'), findsOneWidget);
    });
  });

  group('panel del operador', () {
    testWidgets('toma un reporte y lo pasa a En análisis', (tester) async {
      await abrirDetalle(tester, 2);

      await tocar(tester, find.text('Tomar reporte'));
      expect(find.text('Tomaste el reporte'), findsOneWidget);
      expect(find.text('Asignado a ti'), findsOneWidget);
      expect(find.text('Siguiente parada: En análisis'), findsOneWidget);
      // En Reportado la API todavía no acepta notas.
      expect(find.text('Agregar nota'), findsNothing);

      await tocar(tester, find.text('Pasar a En análisis'));
      expect(find.text('El reporte pasó a En análisis'), findsOneWidget);
      expect(find.text('Siguiente parada: En atención'), findsOneWidget);
      expect(find.text('Agregar nota'), findsOneWidget);
      expect(sesion.cambiosReportes.value, 2);
    });

    testWidgets('no deja resolver sin la foto de la atención', (tester) async {
      await abrirDetalle(tester, 4);

      expect(find.text('Para marcarlo como resuelto'), findsOneWidget);
      expect(
        find.text('Falta. Tómala en el lugar para que Luis vea el resultado.'),
        findsOneWidget,
      );
      expect(boton(tester, 'Marcar como resuelto').onPressed, isNull);

      expect(find.text('Este reporte no tiene fotos'), findsOneWidget);
      await tocar(tester, find.text('Tomar foto de atención'));
      expect(find.text('Se subió la foto de la atención'), findsOneWidget);
      // La foto nueva aparece arriba sin volver a abrir el reporte.
      expect(find.text('Este reporte no tiene fotos'), findsNothing);
      expect(boton(tester, 'Marcar como resuelto').onPressed, isNotNull);

      // Pide confirmar porque ya no se puede regresar.
      await tocar(tester, find.text('Marcar como resuelto'));
      expect(find.text('¿Marcar como resuelto?'), findsOneWidget);
      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text('Marcar como resuelto'),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('El reporte pasó a Resuelto'), findsOneWidget);
      // Ya resuelto no queda nada que hacer.
      expect(find.text('Para marcarlo como resuelto'), findsNothing);
    });

    testWidgets('agrega una nota al recorrido', (tester) async {
      await abrirDetalle(tester, 1);
      final nota = find.descendant(
        of: find.byWidgetPredicate(
          (w) => w is CampoWaypoint && w.etiqueta == 'Nota para el recorrido',
        ),
        matching: find.byType(TextFormField),
      );

      await tocar(tester, find.text('Agregar nota'));
      expect(find.text('Escribe qué hiciste o qué sigue'), findsOneWidget);

      await tester.enterText(nota, 'Se pidió la rampa nueva.');
      await tocar(tester, find.text('Agregar nota'));

      expect(find.text('Se agregó la nota al recorrido'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Se pidió la rampa nueva.'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Se pidió la rampa nueva.'), findsOneWidget);
    });

    testWidgets('quien reportó no ve las acciones del operador', (
      tester,
    ) async {
      await abrirDetalle(
        tester,
        2,
        correo: 'ana@ejemplo.com',
        contrasena: 'contrasena123',
      );

      expect(find.text('Nadie lo ha tomado'), findsNothing);
      expect(find.text('Tomar reporte'), findsNothing);
    });
  });
}
