import 'package:flutter/material.dart';

import 'pantallas/acceso.dart';
import 'pantallas/armazon.dart';
import 'servicios/preferencias.dart';
import 'servicios/sesion.dart';
import 'tema/tema_waypoint.dart';
import 'utilidades/movimiento.dart';

/// Raíz de la aplicación.
class AplicacionWaypoint extends StatefulWidget {
  const AplicacionWaypoint({super.key, this.sesion});

  final Sesion? sesion;

  @override
  State<AplicacionWaypoint> createState() => _EstadoAplicacion();
}

class _EstadoAplicacion extends State<AplicacionWaypoint>
    with WidgetsBindingObserver {
  late final Sesion _sesion = widget.sesion ?? Sesion();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  // La persona puede activar "Reducir movimiento" con la app abierta.
  @override
  void didChangeAccessibilityFeatures() => setState(() {});

  @override
  Widget build(BuildContext context) {
    final preferencias = _sesion.preferencias;
    final sinMovimiento = pidioMenosMovimiento();
    return ListenableBuilder(
      // Al cambiar el tema o el texto en el perfil, toda la app se redibuja.
      listenable: Listenable.merge([
        preferencias.tema,
        preferencias.tamanoTexto,
      ]),
      builder: (context, _) => MaterialApp(
        title: 'Waypoint',
        debugShowCheckedModeBanner: false,
        theme: sinMovimiento
            ? TemaWaypoint.sinMovimiento(TemaWaypoint.claro)
            : TemaWaypoint.claro,
        darkTheme: sinMovimiento
            ? TemaWaypoint.sinMovimiento(TemaWaypoint.oscuro)
            : TemaWaypoint.oscuro,
        // Por defecto sigue el modo claro u oscuro del teléfono.
        themeMode: preferencias.tema.value,
        builder: (context, pagina) => _conAjustesDeAccesibilidad(
          context,
          preferencias.tamanoTexto.value,
          sinMovimiento,
          pagina!,
        ),
        // Con una sesión guardada se entra directo.
        home: _sesion.iniciada
            ? Armazon(sesion: _sesion)
            : PantallaAcceso(sesion: _sesion),
      ),
    );
  }

  // El tamaño del texto elegido se suma al que tenga configurado el teléfono.
  // Y si se pidió menos movimiento, se avisa a las pantallas por el mismo
  // lugar donde ya lo buscan (`MediaQuery.disableAnimationsOf`).
  static Widget _conAjustesDeAccesibilidad(
    BuildContext context,
    TamanoTexto tamano,
    bool sinMovimiento,
    Widget pagina,
  ) {
    final medios = MediaQuery.of(context);
    final delTelefono = medios.textScaler.scale(16) / 16;
    return MediaQuery(
      data: medios.copyWith(
        textScaler: tamano == TamanoTexto.normal
            ? null
            : TextScaler.linear(delTelefono * tamano.factor),
        disableAnimations: medios.disableAnimations || sinMovimiento,
      ),
      child: pagina,
    );
  }
}
