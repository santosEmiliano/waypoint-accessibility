import 'package:flutter/material.dart';

import 'aplicacion.dart';
import 'servicios/sesion.dart';

Future<void> main() async {
  // Hace falta para leer lo guardado en el teléfono antes de runApp.
  WidgetsFlutterBinding.ensureInitialized();
  // Si quedó una sesión guardada, la app abre directo sin pedir el login, y
  // ya con el tema y el tamaño de texto que se eligieron.
  final sesion = Sesion();
  await Future.wait([sesion.restaurar(), sesion.preferencias.cargar()]);
  runApp(AplicacionWaypoint(sesion: sesion));
}
