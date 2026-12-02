import 'package:flutter/material.dart';

import 'pantallas/acceso.dart';
import 'pantallas/armazon.dart';
import 'servicios/sesion.dart';
import 'tema/tema_waypoint.dart';

/// Raíz de la aplicación.
class AplicacionWaypoint extends StatefulWidget {
  const AplicacionWaypoint({super.key, this.sesion});

  final Sesion? sesion;

  @override
  State<AplicacionWaypoint> createState() => _EstadoAplicacion();
}

class _EstadoAplicacion extends State<AplicacionWaypoint> {
  late final Sesion _sesion = widget.sesion ?? Sesion();

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Waypoint',
      debugShowCheckedModeBanner: false,
      theme: TemaWaypoint.claro,
      darkTheme: TemaWaypoint.oscuro,
      // Sigue el modo claro u oscuro que tenga el teléfono.
      themeMode: ThemeMode.system,
      // Con una sesión guardada se entra directo.
      home: _sesion.iniciada
          ? Armazon(sesion: _sesion)
          : PantallaAcceso(sesion: _sesion),
    );
  }
}
