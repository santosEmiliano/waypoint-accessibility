import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:waypoint/pantallas/detalle.dart';
import 'package:waypoint/pantallas/visor_fotos.dart';
import 'package:waypoint/servicios/sesion.dart';
import 'package:waypoint/tema/tema_waypoint.dart';

import 'ayudas/repositorio_prueba.dart';

void main() {
  // Abre el detalle de un reporte con la sesión de alguien ya iniciada.
  Future<Sesion> abrirDetalle(
    WidgetTester tester,
    int id, {
    String correo = 'ana@ejemplo.com',
    String contrasena = 'contrasena123',
    RepositorioPrueba? repositorio,
  }) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);

    final sesion = Sesion(repositorio: repositorio ?? RepositorioPrueba());
    await tester.runAsync(() => sesion.iniciarSesion(correo, contrasena));
    await tester.pumpWidget(
      MaterialApp(
        theme: TemaWaypoint.claro,
        home: PantallaDetalle(sesion: sesion, idReporte: id),
      ),
    );
    await tester.pumpAndSettle();
    return sesion;
  }

  // Baja hasta que se vea el texto.
  Future<void> bajarHasta(WidgetTester tester, Finder texto) =>
      tester.scrollUntilVisible(
        texto,
        200,
        scrollable: find.byType(Scrollable).first,
      );

  testWidgets('muestra los datos del reporte', (tester) async {
    await abrirDetalle(tester, 1);

    expect(find.text('Rampas y accesos'), findsOneWidget);
    expect(find.text('Reporte 1'), findsOneWidget);
    expect(find.text('Rampa rota en el edificio 1'), findsOneWidget);
    expect(find.text('Edificio 1, entrada norte'), findsOneWidget);
    expect(find.text('21.9136, −102.3150'), findsOneWidget);
    expect(
      find.text(
        'La rampa de la entrada norte tiene una grieta y una parte hundida.',
      ),
      findsOneWidget,
    );
    // Es de Ana y ya pasó de Reportado.
    expect(
      find.text('Ya no se puede editar porque está en análisis.'),
      findsOneWidget,
    );
    // A quien lo reportó no se le dice quién lo reportó.
    expect(find.textContaining('Lo reportó'), findsNothing);
  });

  testWidgets('el recorrido dice cuándo y quién movió cada parada', (
    tester,
  ) async {
    await abrirDetalle(tester, 1);
    await bajarHasta(tester, find.text('Resuelto'));

    expect(find.textContaining('lo reportaste tú'), findsOneWidget);
    expect(find.textContaining('Desde el'), findsOneWidget);
    expect(find.text('Se revisó en sitio'), findsOneWidget);
    expect(find.text('Operador de prueba tomó el reporte.'), findsOneWidget);
    expect(find.text('Pendiente'), findsNWidgets(2));

    // Cada parada se lee completa, con su número y si ya pasó.
    String anuncio(String nombre) =>
        tester.getSemantics(find.text(nombre).last).label;
    expect(
      anuncio('Reportado'),
      startsWith('Parada 1 de 4, Reportado, completada.'),
    );
    expect(anuncio('En análisis'), contains('aquí va el reporte'));
    expect(anuncio('Resuelto'), contains('pendiente'));
  });

  testWidgets('sin fotos lo dice, y en Reportado no hay aviso de edición', (
    tester,
  ) async {
    await abrirDetalle(tester, 2);

    expect(find.text('Este reporte no tiene fotos'), findsOneWidget);
    expect(find.textContaining('Ya no se puede editar'), findsNothing);
    // Sin coordenadas no se muestran.
    expect(find.textContaining('−'), findsNothing);
  });

  testWidgets('las fotos se pasan de lado con su contador', (tester) async {
    await abrirDetalle(tester, 3);

    expect(find.text('1 de 2'), findsOneWidget);
    await tester.fling(find.byType(PageView), const Offset(-300, 0), 1000);
    await tester.pumpAndSettle();
    // La segunda es la de la atención.
    expect(find.text('Atención · 2 de 2'), findsOneWidget);
    expect(
      find.bySemanticsLabel(RegExp('^Foto de la atención, 2 de 2')),
      findsOneWidget,
    );
  });

  group('foto a pantalla completa', () {
    Finder dentroDelVisor(Finder f) =>
        find.descendant(of: find.byType(PantallaVisorFotos), matching: f);

    testWidgets('al tocar una foto se abre grande y se cierra', (tester) async {
      await abrirDetalle(tester, 3);
      expect(find.byType(PantallaVisorFotos), findsNothing);

      await tester.tap(find.byType(PageView));
      await tester.pumpAndSettle();

      expect(find.byType(PantallaVisorFotos), findsOneWidget);
      expect(dentroDelVisor(find.text('1 de 2')), findsOneWidget);

      await tester.tap(find.byTooltip('Cerrar'));
      await tester.pumpAndSettle();
      expect(find.byType(PantallaVisorFotos), findsNothing);
    });

    testWidgets('se pasa a la foto de la atención con el dedo', (tester) async {
      await abrirDetalle(tester, 3);
      await tester.tap(find.byType(PageView));
      await tester.pumpAndSettle();

      await tester.fling(
        dentroDelVisor(find.byType(PageView)),
        const Offset(-300, 0),
        1000,
      );
      await tester.pumpAndSettle();

      expect(dentroDelVisor(find.text('Atención · 2 de 2')), findsOneWidget);
    });

    testWidgets('con doble toque se acerca y con otro se aleja', (
      tester,
    ) async {
      await abrirDetalle(tester, 3);
      await tester.tap(find.byType(PageView));
      await tester.pumpAndSettle();

      double escala() => tester
          .widget<InteractiveViewer>(
            dentroDelVisor(find.byType(InteractiveViewer)).first,
          )
          .transformationController!
          .value
          .getMaxScaleOnAxis();
      final foto = dentroDelVisor(find.byType(InteractiveViewer)).first;

      expect(escala(), 1);
      await tester.tap(foto);
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tap(foto);
      await tester.pumpAndSettle();
      expect(escala(), closeTo(2.5, 0.01));

      // Acercada, arrastrar mueve la foto y no pasa a la siguiente.
      await tester.fling(foto, const Offset(-300, 0), 1000);
      await tester.pumpAndSettle();
      expect(dentroDelVisor(find.text('1 de 2')), findsOneWidget);

      await tester.tap(foto);
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tap(foto);
      await tester.pumpAndSettle();
      expect(escala(), 1);
    });

    testWidgets('la tecla Esc la cierra', (tester) async {
      await abrirDetalle(tester, 3);
      await tester.tap(find.byType(PageView));
      await tester.pumpAndSettle();

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();

      expect(find.byType(PantallaVisorFotos), findsNothing);
    });

    testWidgets('el lector de pantalla sabe que se puede abrir', (
      tester,
    ) async {
      final semantica = tester.ensureSemantics();
      await abrirDetalle(tester, 3);

      expect(
        tester.getSemantics(find.bySemanticsLabel(RegExp('^Foto del reporte'))),
        matchesSemantics(
          label: 'Foto del reporte, 1 de 2',
          hint: 'Toca para verla en grande',
          isImage: true,
          isButton: true,
          hasTapAction: true,
        ),
      );
      semantica.dispose();
    });
  });

  testWidgets('un reporte resuelto dice que ya se resolvió', (tester) async {
    await abrirDetalle(tester, 3);

    expect(
      find.text('Ya no se puede editar porque ya se resolvió.'),
      findsOneWidget,
    );
    await bajarHasta(tester, find.text('Se construyó una rampa de concreto.'));
    expect(find.text('Pendiente'), findsNothing);
  });

  testWidgets('un reporte cancelado lo avisa en el recorrido', (tester) async {
    await abrirDetalle(tester, 5);
    await bajarHasta(tester, find.textContaining('Lo cancelaste el'));

    expect(
      find.textContaining(': Ya lo repararon antes de que lo revisaran.'),
      findsOneWidget,
    );
    expect(find.text('No se llegó'), findsNWidgets(3));
  });

  testWidgets('el operador ve quién lo reportó', (tester) async {
    await abrirDetalle(
      tester,
      4,
      correo: 'operador@waypoint.local',
      contrasena: 'Operador123!',
    );

    expect(find.textContaining('Lo reportó Luis Ramírez el'), findsOneWidget);
    expect(find.textContaining('Ya no se puede editar'), findsNothing);
  });

  testWidgets('si falla la carga se puede reintentar', (tester) async {
    await abrirDetalle(
      tester,
      1,
      repositorio: RepositorioPrueba(fallasDetalle: 1),
    );

    expect(find.text('No se pudo conectar con el servidor'), findsOneWidget);
    // Aunque falle se puede volver.
    expect(find.byTooltip('Volver'), findsOneWidget);

    await tester.tap(find.text('Reintentar'));
    await tester.pumpAndSettle();
    expect(find.text('Rampa rota en el edificio 1'), findsOneWidget);
  });

  testWidgets('solo en Reportado se puede editar o cancelar', (tester) async {
    await abrirDetalle(tester, 1);
    expect(find.text('Editar'), findsNothing);
    expect(find.text('Cancelar'), findsNothing);
  });

  testWidgets('Editar abre el formulario con los datos del reporte', (
    tester,
  ) async {
    await abrirDetalle(tester, 2);
    await bajarHasta(tester, find.text('Editar'));
    await tester.tap(find.text('Editar'));
    await tester.pumpAndSettle();

    expect(find.text('Edita tu reporte'), findsOneWidget);
    expect(find.text('Elevador del edificio 3 sin servicio'), findsOneWidget);
  });

  group('actualizar el detalle', () {
    testWidgets('el aviso de actualizar vuelve a pedir el reporte', (
      tester,
    ) async {
      final repositorio = RepositorioPrueba();
      final sesion = await abrirDetalle(tester, 1, repositorio: repositorio);
      expect(repositorio.detallesPedidos, 1);

      // Lo que hacen el botón Actualizar de la web y agitar el teléfono.
      sesion.avisarCambio();
      await tester.pumpAndSettle();

      expect(repositorio.detallesPedidos, 2);
      // Sigue mostrando el reporte, sin quedarse en "Cargando".
      expect(find.text('Rampa rota en el edificio 1'), findsOneWidget);
    });

    testWidgets('al salir del detalle ya no escucha los avisos', (
      tester,
    ) async {
      final repositorio = RepositorioPrueba();
      final sesion = await abrirDetalle(tester, 1, repositorio: repositorio);

      await tester.pumpWidget(const SizedBox());
      sesion.avisarCambio();
      await tester.pumpAndSettle();

      expect(repositorio.detallesPedidos, 1);
    });

    testWidgets('cancelar desde el detalle lo recarga una sola vez', (
      tester,
    ) async {
      final repositorio = RepositorioPrueba();
      await abrirDetalle(tester, 2, repositorio: repositorio);
      expect(repositorio.detallesPedidos, 1);

      await bajarHasta(tester, find.text('Cancelar'));
      await tester.tap(find.text('Cancelar'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField), 'Ya lo arreglaron');
      await tester.tap(find.text('Cancelar reporte'));
      await tester.pumpAndSettle();

      expect(repositorio.detallesPedidos, 2);
    });
  });

  testWidgets('se cancela con una razón y el recorrido lo muestra', (
    tester,
  ) async {
    await abrirDetalle(tester, 2);
    await bajarHasta(tester, find.text('Cancelar'));
    await tester.tap(find.text('Cancelar'));
    await tester.pumpAndSettle();

    expect(find.text('¿Cancelar este reporte?'), findsOneWidget);
    await tester.enterText(find.byType(TextFormField), 'Ya lo arreglaron');
    await tester.tap(find.text('Cancelar reporte'));
    await tester.pumpAndSettle();

    expect(find.text('Se canceló el reporte'), findsOneWidget);
    // Ya no se puede editar ni cancelar otra vez.
    expect(find.text('Editar'), findsNothing);
    await bajarHasta(tester, find.textContaining('Lo cancelaste el'));
    expect(find.textContaining(': Ya lo arreglaron.'), findsOneWidget);
  });

  testWidgets('Mantener reporte cierra la hoja sin cancelar', (tester) async {
    await abrirDetalle(tester, 2);
    await bajarHasta(tester, find.text('Cancelar'));
    await tester.tap(find.text('Cancelar'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Mantener reporte'));
    await tester.pumpAndSettle();

    expect(find.text('¿Cancelar este reporte?'), findsNothing);
    expect(find.text('Editar'), findsOneWidget);
  });
}
