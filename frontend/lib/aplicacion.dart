import 'package:flutter/material.dart';

import 'pantallas/acceso.dart';
import 'pantallas/armazon.dart';
import 'servicios/preferencias.dart';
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
    final preferencias = _sesion.preferencias;
    return ListenableBuilder(
      // Al cambiar el tema o el texto en el perfil, toda la app se redibuja.
      listenable: Listenable.merge([
        preferencias.tema,
        preferencias.tamanoTexto,
      ]),
      builder: (context, _) => MaterialApp(
        title: 'Waypoint',
        debugShowCheckedModeBanner: false,
        theme: TemaWaypoint.claro,
        darkTheme: TemaWaypoint.oscuro,
        // Por defecto sigue el modo claro u oscuro del teléfono.
        themeMode: preferencias.tema.value,
        builder: (context, pagina) =>
            _conTamanoDeTexto(context, preferencias.tamanoTexto.value, pagina!),
        // Con una sesión guardada se entra directo.
        home: _sesion.iniciada
            ? Armazon(sesion: _sesion)
            : PantallaAcceso(sesion: _sesion),
      ),
    );
  }

  // El tamaño elegido se suma al que tenga configurado el teléfono.
  static Widget _conTamanoDeTexto(
    BuildContext context,
    TamanoTexto tamano,
    Widget pagina,
  ) {
    if (tamano == TamanoTexto.normal) return pagina;
    final medios = MediaQuery.of(context);
    final delTelefono = medios.textScaler.scale(16) / 16;
    return MediaQuery(
      data: medios.copyWith(
        textScaler: TextScaler.linear(delTelefono * tamano.factor),
      ),
      child: pagina,
    );
  }
}
