import 'package:flutter/material.dart';

import '../componentes/cabecera_marca.dart';
import '../modelos/registro_pendiente.dart';
import '../servicios/sesion.dart';
import 'armazon.dart';
import 'inicio_sesion.dart';
import 'registro.dart';
import 'verificacion.dart';

/// Primera pantalla de la app. Es una sola pantalla con tres vistas, iniciar sesión,
/// crear la cuenta y escribir el código que llega al correo. En todas el header con
/// la marca se queda y solo cambia de tamaño, y los formularios se deslizan de lado.
class PantallaAcceso extends StatefulWidget {
  const PantallaAcceso({super.key, required this.sesion});

  final Sesion sesion;

  @override
  State<PantallaAcceso> createState() => _EstadoAcceso();
}

// En este orden se deslizan: al avanzar, lo nuevo llega por la derecha.
enum _Vista { entrar, registro, verificar }

class _EstadoAcceso extends State<PantallaAcceso> {
  static const _llaveEntrar = ValueKey('entrar');
  static const _llaveRegistro = ValueKey('registro');
  static const _llaveVerificar = ValueKey('verificar');

  _Vista _vista = _Vista.entrar;
  _Vista _anterior = _Vista.entrar;

  // El registro que espera su código, y lo escrito para no perderlo si la
  // persona regresa a cambiar el correo.
  RegistroPendiente? _pendiente;
  String _nombre = '';

  void _cambiarVista(_Vista vista) {
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _anterior = _vista;
      _vista = vista;
    });
  }

  void _verificar(RegistroPendiente pendiente, String nombre) {
    _pendiente = pendiente;
    _nombre = nombre;
    _cambiarVista(_Vista.verificar);
  }

  void _entrarALaApp() {
    // Reemplaza la pantalla para que no se pueda volver al inicio de sesión.
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(builder: (_) => Armazon(sesion: widget.sesion)),
    );
  }

  Widget _transicion(Widget hijo, Animation<double> animacion) {
    final llaveActual = switch (_vista) {
      _Vista.entrar => _llaveEntrar,
      _Vista.registro => _llaveRegistro,
      _Vista.verificar => _llaveVerificar,
    };
    final entrante = hijo.key == llaveActual;
    // Al avanzar el formulario nuevo llega por la derecha y el viejo se va por
    // la izquierda, mientras que al volver, es al revés.
    final sentido = _vista.index >= _anterior.index ? 1.0 : -1.0;
    final desde = Offset((entrante ? sentido : -sentido) * 0.12, 0);

    Widget resultado = FadeTransition(
      opacity: animacion,
      child: SlideTransition(
        position: Tween<Offset>(
          begin: desde,
          end: Offset.zero,
        ).animate(animacion),
        child: hijo,
      ),
    );
    // El formulario que se va ya no se puede tocar ni leer.
    if (!entrante) {
      resultado = IgnorePointer(
        child: ExcludeFocus(child: ExcludeSemantics(child: resultado)),
      );
    }
    return resultado;
  }

  @override
  Widget build(BuildContext context) {
    final sinMovimiento = MediaQuery.disableAnimationsOf(context);
    return Scaffold(
      body: SingleChildScrollView(
        // Al arrastrar la pantalla el teclado se cierra.
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        child: Column(
          children: [
            CabeceraMarca(registro: _vista != _Vista.entrar),
            AnimatedSwitcher(
              duration: sinMovimiento
                  ? Duration.zero
                  : const Duration(milliseconds: 700),
              reverseDuration: sinMovimiento
                  ? Duration.zero
                  : const Duration(milliseconds: 300),
              // El formulario nuevo espera un poco a que el otro se vaya.
              switchInCurve: const Interval(0.3, 1, curve: Curves.easeOutCubic),
              switchOutCurve: const Interval(0, 0.7),
              transitionBuilder: _transicion,
              layoutBuilder: (actual, anteriores) => Stack(
                alignment: Alignment.topCenter,
                children: [...anteriores, ?actual],
              ),
              child: switch (_vista) {
                _Vista.entrar => FormularioInicioSesion(
                  key: _llaveEntrar,
                  sesion: widget.sesion,
                  alEntrar: _entrarALaApp,
                  alCrearCuenta: () => _cambiarVista(_Vista.registro),
                ),
                _Vista.registro => FormularioRegistro(
                  key: _llaveRegistro,
                  sesion: widget.sesion,
                  alVerificar: _verificar,
                  alIrAEntrar: () => _cambiarVista(_Vista.entrar),
                  nombreInicial: _nombre,
                  correoInicial: _pendiente?.correo ?? '',
                ),
                _Vista.verificar => FormularioVerificacion(
                  key: _llaveVerificar,
                  sesion: widget.sesion,
                  pendiente: _pendiente!,
                  alEntrar: _entrarALaApp,
                  alVolver: () => _cambiarVista(_Vista.registro),
                ),
              },
            ),
          ],
        ),
      ),
    );
  }
}
