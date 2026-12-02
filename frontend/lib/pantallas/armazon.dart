import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../componentes/dock_flotante.dart';
import '../componentes/encabezado_web.dart';
import '../modelos/reporte.dart';
import '../rutas/destinos.dart';
import '../servicios/dispositivo.dart';
import '../servicios/sesion.dart';
import 'acceso.dart';
import 'administracion.dart';
import 'detalle.dart';
import 'formulario.dart';
import 'listado.dart';
import 'perfil.dart';
import 'principal.dart';

/// Desde este ancho se usa el encabezado en lugar del dock.
const double anchoEscritorio = 840;

/// Marco con la navegación de la app, el dock en el celular, encabezado en web y escritorio.
class Armazon extends StatefulWidget {
  const Armazon({super.key, required this.sesion, this.dispositivo});

  final Sesion sesion;

  /// Sin uno, usa el teléfono de verdad.
  final Dispositivo? dispositivo;

  @override
  State<Armazon> createState() => _EstadoArmazon();
}

class _EstadoArmazon extends State<Armazon> {
  // Posición de la sección que se está viendo.
  int _indice = 0;

  // Inicio deja aquí la parada que se tocó y el listado se filtra por ella.
  final _paradaPedida = ValueNotifier<int?>(null);

  final _navegadores = <Seccion, GlobalKey<NavigatorState>>{};

  late final Dispositivo _dispositivo = widget.dispositivo ?? Dispositivo();
  StreamSubscription<void>? _agitaciones;

  GlobalKey<NavigatorState> _navegador(Seccion seccion) =>
      _navegadores.putIfAbsent(seccion, GlobalKey<NavigatorState>.new);

  // Cierra lo que se haya abierto encima de la sección.
  void _volverAlInicioDe(Seccion seccion) {
    _navegador(seccion).currentState?.popUntil((ruta) => ruta.isFirst);
  }

  @override
  void initState() {
    super.initState();
    widget.sesion.sesionVencida.addListener(_alVencerSesion);
    _agitaciones = _dispositivo.agitaciones.listen((_) => _alAgitar());
  }

  @override
  void dispose() {
    _agitaciones?.cancel();
    widget.sesion.sesionVencida.removeListener(_alVencerSesion);
    _paradaPedida.dispose();
    super.dispose();
  }

  // Si el token ya no sirve (venció o se cerró en otro lado) se cierra todo lo
  // abierto y se regresa al inicio de sesión, como pide el contrato de la API.
  void _alVencerSesion() {
    final mensajes = ScaffoldMessenger.of(context);
    Navigator.of(context, rootNavigator: true).pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => PantallaAcceso(sesion: widget.sesion)),
      (_) => false,
    );
    mensajes
      ..hideCurrentSnackBar()
      ..showSnackBar(
        const SnackBar(
          content: Text('Tu sesión terminó. Vuelve a iniciar sesión.'),
        ),
      );
  }

  // Vuelve a pedir los datos de Inicio, Reportes y la Bandeja.
  void _actualizar() {
    widget.sesion.avisarCambio();
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        const SnackBar(
          content: Text('Actualizando…'),
          duration: Duration(seconds: 1),
        ),
      );
  }

  // Agitar el teléfono actualiza, pero no con el formulario abierto encima.
  void _alAgitar() {
    if (!mounted || !(ModalRoute.of(context)?.isCurrent ?? true)) return;
    HapticFeedback.mediumImpact();
    _actualizar();
  }

  Widget _pagina(Seccion seccion, List<Destino> destinos) {
    return switch (seccion) {
      Seccion.inicio => PantallaPrincipal(
        sesion: widget.sesion,
        alVerParada: (idEstado) {
          _paradaPedida.value = idEstado;
          _volverAlInicioDe(Seccion.reportes);
          setState(() {
            _indice = destinos.indexWhere((d) => d.seccion == Seccion.reportes);
          });
        },
        alReportar: _abrirFormulario,
      ),
      Seccion.reportes => PantallaListado(
        sesion: widget.sesion,
        paradaPedida: _paradaPedida,
      ),
      Seccion.bandeja => PantallaAdministracion(sesion: widget.sesion),
      Seccion.perfil => PantallaPerfil(sesion: widget.sesion),
      // "Nuevo" no es una sección, es un formulario, por lo que aquí no se muestra.
      Seccion.nuevo => const SizedBox.shrink(),
    };
  }

  // El formulario se abre encima de todo, sin el dock. Al enviar, se pasa a
  // Reportes y se abre el detalle del reporte nuevo.
  Future<void> _abrirFormulario() async {
    final nuevo = await Navigator.of(context).push<Reporte>(
      MaterialPageRoute(
        builder: (_) => PantallaFormulario(sesion: widget.sesion),
      ),
    );
    if (nuevo == null || !mounted) return;

    final esOperador = widget.sesion.usuario?.esOperador ?? false;
    final destinos = destinosPara(esOperador ? Rol.operador : Rol.usuario);
    setState(() {
      _indice = destinos.indexWhere((d) => d.seccion == Seccion.reportes);
    });
    _volverAlInicioDe(Seccion.reportes);
    _navegador(Seccion.reportes).currentState?.push(
      MaterialPageRoute(
        builder: (_) =>
            PantallaDetalle(sesion: widget.sesion, idReporte: nuevo.id),
      ),
    );
  }

  void _elegir(Destino destino, int indice) {
    if (destino.esAccion) {
      _abrirFormulario();
      return;
    }
    // Tocar la sección en la que ya se está regresa a su pantalla principal.
    if (indice == _indice) _volverAlInicioDe(destino.seccion);
    setState(() => _indice = indice);
  }

  Widget _seccion(Destino destino, List<Destino> destinos, bool visible) {
    final pagina = _pagina(destino.seccion, destinos);
    // El perfil no abre nada encima y al salir reemplaza toda la app, así
    // que usa el navegador principal.
    if (destino.esAccion || destino.seccion == Seccion.perfil) return pagina;
    final llave = _navegador(destino.seccion);
    // El botón de atrás propio del sistema cierra primero lo abierto en la sección
    // visible.
    return NavigatorPopHandler(
      enabled: visible,
      onPopWithResult: (_) => llave.currentState?.maybePop(),
      child: Navigator(
        key: llave,
        onGenerateRoute: (_) => MaterialPageRoute(builder: (_) => pagina),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // Los botones salen del rol de quien inició sesión.
    final esOperador = widget.sesion.usuario?.esOperador ?? false;
    final destinos = destinosPara(esOperador ? Rol.operador : Rol.usuario);
    void alElegir(int i) => _elegir(destinos[i], i);

    // IndexedStack deja cada sección cargada al cambiar de una a otra.
    final contenido = IndexedStack(
      index: _indice,
      children: [
        for (var i = 0; i < destinos.length; i++)
          _seccion(destinos[i], destinos, i == _indice),
      ],
    );

    return LayoutBuilder(
      builder: (context, medidas) {
        if (medidas.maxWidth >= anchoEscritorio) {
          return Scaffold(
            // Cada página tiene su propio Scaffold y es ese el que se acomoda
            // al teclado. Si este también lo hiciera, se restaría dos veces.
            resizeToAvoidBottomInset: false,
            body: Column(
              children: [
                EncabezadoWeb(
                  destinos: destinos,
                  indice: _indice,
                  alElegir: alElegir,
                  alActualizar: _actualizar,
                ),
                Expanded(child: contenido),
              ],
            ),
          );
        }

        // El dock flota encima de las páginas. Se suma su alto al margen de
        // abajo para que el SafeArea de cada página no deje nada tapado.
        final medios = MediaQuery.of(context);
        final abajo = medios.padding.bottom < 16 ? 16.0 : medios.padding.bottom;
        // Con el teclado abierto el dock se esconde, ocuparía el poco espacio
        // que queda arriba del teclado.
        final hayTeclado = medios.viewInsets.bottom > 0;
        return Scaffold(
          // Cada página tiene su propio Scaffold y es ese el que se acomoda
          // al teclado. Si este también lo hiciera, el alto del teclado se
          // restaría dos veces y la página quedaría como una franja arriba.
          resizeToAvoidBottomInset: false,
          body: Stack(
            children: [
              MediaQuery(
                data: medios.copyWith(
                  padding: medios.padding.copyWith(
                    bottom: hayTeclado ? medios.padding.bottom : abajo + 70,
                  ),
                ),
                child: contenido,
              ),
              if (!hayTeclado)
                Align(
                  alignment: Alignment.bottomCenter,
                  child: SafeArea(
                    minimum: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                    child: DockFlotante(
                      destinos: destinos,
                      indice: _indice,
                      alElegir: alElegir,
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}
