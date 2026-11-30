import 'package:flutter/material.dart';

import 'aplicacion.dart';
import 'servicios/sesion.dart';

Future<void> main() async {
  // Hace falta para leer lo guardado en el teléfono antes de runApp.
  WidgetsFlutterBinding.ensureInitialized();
  // Si quedó una sesión guardada, la app abre directo sin pedir el login.
  final sesion = Sesion();
  await sesion.restaurar();
  runApp(AplicacionWaypoint(sesion: sesion));
}
