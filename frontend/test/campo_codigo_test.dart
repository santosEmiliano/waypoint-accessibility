import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:waypoint/componentes/campo_codigo.dart';
import 'package:waypoint/tema/tema_waypoint.dart';

void main() {
  late TextEditingController controlador;
  late List<String> completos;

  setUp(() {
    controlador = TextEditingController();
    completos = [];
  });

  tearDown(() => controlador.dispose());

  Future<void> abrir(WidgetTester tester, {String? error}) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: TemaWaypoint.claro,
        home: Scaffold(
          body: Padding(
            padding: const EdgeInsets.all(24),
            child: CampoCodigo(
              controlador: controlador,
              error: error,
              alCompletar: completos.add,
            ),
          ),
        ),
      ),
    );
  }

  testWidgets('cada dígito aparece en su casilla', (tester) async {
    await abrir(tester);

    await tester.enterText(find.byType(TextField), '0428');
    await tester.pump();

    for (final digito in ['0', '4', '2', '8']) {
      expect(find.text(digito), findsOneWidget);
    }
    expect(completos, isEmpty);
  });

  testWidgets('solo acepta dígitos y no pasa de 6', (tester) async {
    await abrir(tester);

    await tester.enterText(find.byType(TextField), '04a2-81734');
    await tester.pump();

    expect(controlador.text, '042817');
  });

  testWidgets('avisa cuando se escribe el último dígito', (tester) async {
    await abrir(tester);

    await tester.enterText(find.byType(TextField), '04281');
    await tester.pump();
    expect(completos, isEmpty);

    await tester.enterText(find.byType(TextField), '042817');
    await tester.pump();
    expect(completos, ['042817']);
  });

  testWidgets('pide al teléfono el código que llegó al correo', (tester) async {
    await abrir(tester);

    final campo = tester.widget<TextField>(find.byType(TextField));
    expect(campo.autofillHints, contains(AutofillHints.oneTimeCode));
    expect(campo.keyboardType, TextInputType.number);
  });

  testWidgets('el error se muestra debajo', (tester) async {
    await abrir(tester, error: 'El código no es correcto');

    expect(find.text('El código no es correcto'), findsOneWidget);
  });

  testWidgets('el lector de pantalla lo anuncia como un solo campo', (
    tester,
  ) async {
    final semantica = tester.ensureSemantics();
    await abrir(tester);

    expect(find.bySemanticsLabel('Código de 6 dígitos'), findsOneWidget);
    // Las casillas son solo dibujo y no se leen una por una.
    expect(find.bySemanticsLabel('0'), findsNothing);
    semantica.dispose();
  });
}
