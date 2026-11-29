import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:waypoint/componentes/campo_waypoint.dart';
import 'package:waypoint/modelos/reporte.dart';
import 'package:waypoint/pantallas/formulario.dart';
import 'package:waypoint/servicios/datos_ejemplo.dart';
import 'package:waypoint/servicios/dispositivo.dart';
import 'package:waypoint/servicios/sesion.dart';
import 'package:waypoint/tema/tema_waypoint.dart';

import 'ayudas/repositorio_prueba.dart';

/// La cámara, la galería y el GPS de mentira.
class DispositivoFalso extends Dispositivo {
  DispositivoFalso({this.errorUbicacion});

  final ErrorUbicacion? errorUbicacion;
  int fotosTomadas = 0;

  @override
  bool get tieneCamara => true;

  FotoElegida _foto() => FotoElegida(
    // Un PNG de 1 × 1 para que Image.memory tenga algo que dibujar.
    bytes: Uint8List.fromList(_png),
    nombre: 'foto-${++fotosTomadas}.jpg',
  );

  @override
  Future<FotoElegida?> tomarFoto() async => _foto();

  @override
  Future<List<FotoElegida>> elegirFotos({required int limite}) async => [
    for (var i = 0; i < 2 && i < limite; i++) _foto(),
  ];

  @override
  Future<Ubicacion> tomarUbicacion() async {
    if (errorUbicacion case final error?) throw error;
    return const Ubicacion(
      latitud: 21.91381234,
      longitud: -102.31,
      precision: 8,
    );
  }

  @override
  Future<void> abrirAjustes() async {}
}

const _png = [
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D, //
  0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
  0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4, 0x89, 0x00, 0x00, 0x00,
  0x0D, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x63, 0xF8, 0xCF, 0xC0, 0xF0,
  0x1F, 0x00, 0x05, 0x00, 0x01, 0xFF, 0x89, 0x99, 0x3D, 0x1D, 0x00, 0x00,
  0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82,
];

void main() {
  late Sesion sesion;
  late DispositivoFalso dispositivo;

  // Lo que regresó el formulario al cerrarse.
  Reporte? resultado;
  var cerrado = false;

  // Abre el formulario desde una pantalla vacía, como lo hace la app.
  Future<void> abrir(
    WidgetTester tester, {
    Reporte? reporte,
    ErrorUbicacion? errorUbicacion,
  }) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);

    sesion = Sesion(repositorio: RepositorioPrueba());
    dispositivo = DispositivoFalso(errorUbicacion: errorUbicacion);
    resultado = null;
    cerrado = false;
    await tester.runAsync(
      () => sesion.iniciarSesion('ana@ejemplo.com', 'contrasena123'),
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: TemaWaypoint.claro,
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: FilledButton(
                onPressed: () async {
                  resultado = await Navigator.of(context).push<Reporte>(
                    MaterialPageRoute(
                      builder: (_) => PantallaFormulario(
                        sesion: sesion,
                        reporte: reporte,
                        dispositivo: dispositivo,
                      ),
                    ),
                  );
                  cerrado = true;
                },
                child: const Text('Abrir'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Abrir'));
    await tester.pumpAndSettle();
  }

  // El campo de texto con esa etiqueta.
  Finder campo(String etiqueta) => find.descendant(
    of: find.byWidgetPredicate(
      (w) => w is CampoWaypoint && w.etiqueta == etiqueta,
    ),
    matching: find.byType(TextFormField),
  );

  Future<void> tocar(WidgetTester tester, Finder boton) async {
    await tester.ensureVisible(boton);
    await tester.pumpAndSettle();
    await tester.tap(boton);
    await tester.pumpAndSettle();
  }

  Future<void> llenarPaso1(WidgetTester tester) async {
    await tocar(tester, find.text('Baños'));
    await tester.enterText(campo('Título corto'), 'Baño sin barra de apoyo');
    await tester.enterText(
      campo('Describe el problema'),
      'No hay barra junto al inodoro.',
    );
    await tocar(tester, find.text('Continuar'));
  }

  testWidgets('el paso 1 avisa lo que falta', (tester) async {
    await abrir(tester);

    expect(find.text('¿Qué barrera encontraste?'), findsOneWidget);
    expect(find.bySemanticsLabel('Paso 1 de 2, Qué pasa'), findsOneWidget);

    await tocar(tester, find.text('Continuar'));

    expect(find.text('Elige una categoría'), findsOneWidget);
    expect(find.text('Escribe un título corto'), findsOneWidget);
    expect(find.text('Describe el problema'), findsNWidgets(2));
    expect(find.text('¿Dónde está?'), findsNothing);
  });

  testWidgets('la categoría elegida se anuncia como seleccionada', (
    tester,
  ) async {
    await abrir(tester);
    await tocar(tester, find.text('Baños'));

    final banos = tester.getSemantics(find.bySemanticsLabel('Baños'));
    expect(banos.flagsCollection.isSelected.toBoolOrNull(), isTrue);
    final otro = tester.getSemantics(find.bySemanticsLabel('Otro'));
    expect(otro.flagsCollection.isSelected.toBoolOrNull(), isFalse);
  });

  testWidgets('al continuar toma la ubicación y pide referencia y foto', (
    tester,
  ) async {
    await abrir(tester);
    await llenarPaso1(tester);

    expect(find.text('¿Dónde está?'), findsOneWidget);
    expect(find.text('Tomamos tu ubicación'), findsOneWidget);
    expect(find.text('21.9138, −102.3100'), findsOneWidget);
    expect(find.text('Precisión de 8 m'), findsOneWidget);

    await tocar(tester, find.text('Enviar reporte'));
    expect(find.text('Escribe una referencia del lugar'), findsOneWidget);
    expect(find.text('Agrega al menos una foto'), findsOneWidget);
    expect(cerrado, isFalse);
  });

  testWidgets('envía el reporte con su ubicación y su foto', (tester) async {
    await abrir(tester);
    await llenarPaso1(tester);
    await tester.enterText(campo('Referencia del lugar'), 'Edificio 5');
    await tocar(tester, find.text('Tomar foto'));
    expect(find.text('Portada'), findsOneWidget);

    await tocar(tester, find.text('Enviar reporte'));

    expect(cerrado, isTrue);
    final nuevo = resultado!;
    expect(nuevo.titulo, 'Baño sin barra de apoyo');
    expect(nuevo.categoria.nombre, 'Baños');
    expect(nuevo.ubicacion, 'Edificio 5');
    // Se redondea a los 6 decimales que acepta la API.
    expect(nuevo.latitud, 21.913812);
    expect(find.text('Se envió tu reporte'), findsOneWidget);
    expect(sesion.cambiosReportes.value, 1);

    final fotos = await tester.runAsync(
      () => sesion.repositorio.listarEvidencias(nuevo.id),
    );
    expect(fotos, hasLength(1));
  });

  testWidgets('se pueden quitar las fotos que todavía no se envían', (
    tester,
  ) async {
    await abrir(tester);
    await llenarPaso1(tester);
    await tocar(tester, find.text('Galería'));

    expect(find.bySemanticsLabel('Foto 1 de 2, portada'), findsOneWidget);
    expect(find.bySemanticsLabel('Foto 2 de 2'), findsOneWidget);

    await tocar(tester, find.byTooltip('Quitar la foto 1'));

    expect(find.bySemanticsLabel('Foto 1 de 1, portada'), findsOneWidget);
  });

  testWidgets('sin permiso de ubicación se envía solo con la referencia', (
    tester,
  ) async {
    await abrir(
      tester,
      errorUbicacion: const ErrorUbicacion(
        'No diste permiso de ubicación. Puedes darlo en Ajustes.',
        irAAjustes: true,
      ),
    );
    await llenarPaso1(tester);

    expect(find.text('Sin ubicación'), findsOneWidget);
    expect(find.text('Abrir Ajustes'), findsOneWidget);

    await tester.enterText(campo('Referencia del lugar'), 'Edificio 5');
    await tocar(tester, find.text('Tomar foto'));
    await tocar(tester, find.text('Enviar reporte'));

    expect(resultado!.latitud, isNull);
    expect(resultado!.longitud, isNull);
  });

  testWidgets('Atrás regresa al paso 1 sin perder lo escrito', (tester) async {
    await abrir(tester);
    await llenarPaso1(tester);
    await tocar(tester, find.text('Atrás'));

    expect(find.text('¿Qué barrera encontraste?'), findsOneWidget);
    expect(find.text('Baño sin barra de apoyo'), findsOneWidget);
  });

  testWidgets('cerrar con algo escrito pregunta antes', (tester) async {
    await abrir(tester);
    await tester.enterText(campo('Título corto'), 'Algo');
    await tester.pump();

    await tocar(tester, find.byTooltip('Cerrar sin enviar'));
    expect(find.text('¿Cerrar sin enviar?'), findsOneWidget);

    await tocar(tester, find.text('Seguir aquí'));
    expect(cerrado, isFalse);
    expect(find.text('Algo'), findsOneWidget);

    await tocar(tester, find.byTooltip('Cerrar sin enviar'));
    await tocar(
      tester,
      find.widgetWithText(OutlinedButton, 'Cerrar sin enviar'),
    );
    expect(cerrado, isTrue);
    expect(resultado, isNull);
  });

  testWidgets('al editar trae los datos y guarda los cambios', (tester) async {
    // El 2 es de Ana y sigue en Reportado, sin ubicación ni fotos.
    final reporte = DatosEjemplo.reportes().firstWhere((r) => r.id == 2);
    await abrir(tester, reporte: reporte);

    expect(find.text('Edita tu reporte'), findsOneWidget);
    expect(find.text('Elevador del edificio 3 sin servicio'), findsOneWidget);
    final elevadores = tester.getSemantics(find.bySemanticsLabel('Elevadores'));
    expect(elevadores.flagsCollection.isSelected.toBoolOrNull(), isTrue);

    await tester.enterText(campo('Título corto'), 'Elevador apagado');
    await tocar(tester, find.text('Continuar'));

    // Al editar no se toma la ubicación sola.
    expect(find.text('Sin ubicación'), findsOneWidget);
    expect(find.text('Edificio 3, planta baja'), findsOneWidget);

    await tocar(tester, find.text('Guardar cambios'));

    expect(resultado!.titulo, 'Elevador apagado');
    expect(find.text('Se guardaron los cambios'), findsOneWidget);
  });
}
