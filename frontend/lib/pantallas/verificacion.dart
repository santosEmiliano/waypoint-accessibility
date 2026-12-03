import 'dart:async';

import 'package:flutter/material.dart';

import '../componentes/campo_codigo.dart';
import '../modelos/registro_pendiente.dart';
import '../servicios/config_api.dart';
import '../servicios/error_api.dart';
import '../servicios/repositorio_falso.dart';
import '../servicios/sesion.dart';
import '../tema/colores_waypoint.dart';

/// El último paso de crear la cuenta: escribir el código que llegó al correo.
/// Lo muestra [PantallaAcceso] debajo de la cabecera.
class FormularioVerificacion extends StatefulWidget {
  const FormularioVerificacion({
    super.key,
    required this.sesion,
    required this.pendiente,
    required this.alEntrar,
    required this.alVolver,
  });

  final Sesion sesion;

  /// El registro que está esperando su código.
  final RegistroPendiente pendiente;

  /// Se llama cuando el código es bueno y la sesión ya quedó iniciada.
  final VoidCallback alEntrar;

  /// Se llama al querer cambiar el correo, o cuando el registro ya no sirve.
  final VoidCallback alVolver;

  @override
  State<FormularioVerificacion> createState() =>
      _EstadoFormularioVerificacion();
}

class _EstadoFormularioVerificacion extends State<FormularioVerificacion> {
  static const _largoCodigo = 6;

  final _codigo = TextEditingController();
  final _foco = FocusNode();
  bool _ocupado = false;
  String? _error;

  // Segundos que faltan para poder pedir otro código.
  late int _espera = widget.pendiente.reenviarEnSegundos;
  Timer? _reloj;

  @override
  void initState() {
    super.initState();
    _iniciarReloj();
  }

  @override
  void dispose() {
    _reloj?.cancel();
    _codigo.dispose();
    _foco.dispose();
    super.dispose();
  }

  void _iniciarReloj() {
    _reloj?.cancel();
    if (_espera <= 0) return;
    _reloj = Timer.periodic(const Duration(seconds: 1), (reloj) {
      if (!mounted) return;
      setState(() => _espera--);
      if (_espera <= 0) reloj.cancel();
    });
  }

  // Después de un error se le devuelve el teclado al campo.
  void _devolverFoco() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _foco.requestFocus();
    });
  }

  void _avisar(String mensaje) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(mensaje)));
  }

  // El registro ya no sirve (venció o ya existe la cuenta): se regresa al registro.
  void _volverConAviso(String mensaje) {
    _avisar(mensaje);
    widget.alVolver();
  }

  Future<void> _verificar() async {
    if (_ocupado || _codigo.text.length != _largoCodigo) return;
    setState(() {
      _ocupado = true;
      _error = null;
    });
    try {
      await widget.sesion.verificarCorreo(
        widget.pendiente.correo,
        _codigo.text,
      );
      if (!mounted) return;
      widget.alEntrar();
      return;
    } on ErrorApi catch (e) {
      if (!mounted) return;
      if (e.esCodigoVencido) {
        _volverConAviso('El código venció. Crea tu cuenta otra vez.');
        return;
      }
      if (e.codigo == 'CORREO_REGISTRADO') {
        _volverConAviso('Ya existe una cuenta con ese correo.');
        return;
      }
      setState(() {
        _error = e.esCodigoIncorrecto
            ? _textoIncorrecto(e.intentosRestantes)
            : e.mensaje;
        _codigo.clear();
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _error = 'No se pudo verificar el código. Inténtalo de nuevo.';
        _codigo.clear();
      });
    }
    if (mounted) {
      setState(() => _ocupado = false);
      _devolverFoco();
    }
  }

  String _textoIncorrecto(int? quedan) {
    if (quedan == null) return 'El código no es correcto.';
    final intentos = quedan == 1
        ? 'Te queda 1 intento.'
        : 'Te quedan $quedan intentos.';
    return 'El código no es correcto. $intentos';
  }

  Future<void> _reenviar() async {
    if (_ocupado || _espera > 0) return;
    setState(() {
      _ocupado = true;
      _error = null;
    });
    try {
      final nuevo = await widget.sesion.reenviarCodigo(widget.pendiente.correo);
      if (!mounted) return;
      _codigo.clear();
      _espera = nuevo.reenviarEnSegundos;
      _iniciarReloj();
      _avisar('Te mandamos otro código.');
    } on ErrorApi catch (e) {
      if (!mounted) return;
      if (e.esCodigoVencido) {
        _volverConAviso('El registro venció. Crea tu cuenta otra vez.');
        return;
      }
      if (e.esDemasiadosCodigos) {
        // Sin el encabezado Retry-After (en la web no siempre se puede leer)
        // se espera lo mismo que entre un código y otro.
        _espera = e.reintentarEnSegundos ?? 60;
        _iniciarReloj();
      }
      _avisar(e.mensaje);
    } catch (_) {
      if (mounted) _avisar('No se pudo mandar el código. Inténtalo de nuevo.');
    }
    if (mounted) {
      setState(() => _ocupado = false);
      _devolverFoco();
    }
  }

  // "42 s" y, si falta más de un minuto, "3 min".
  String _textoEspera(int segundos) =>
      segundos > 60 ? '${(segundos / 60).ceil()} min' : '$segundos s';

  @override
  Widget build(BuildContext context) {
    final c = context.colores;
    final texto = Theme.of(context).textTheme;
    final minutos = (widget.pendiente.venceEnSegundos / 60).ceil();

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 32, 24, 32),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Es decorado, el título ya dice de qué se trata.
              ExcludeSemantics(
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Container(
                    width: 56,
                    height: 56,
                    decoration: BoxDecoration(
                      color: c.guia,
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      Icons.mark_email_unread_outlined,
                      color: c.sobreGuia,
                      size: 28,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 20),
              Semantics(
                header: true,
                child: Text('Revisa tu correo', style: texto.headlineMedium),
              ),
              const SizedBox(height: 8),
              Text.rich(
                TextSpan(
                  style: texto.bodyLarge,
                  children: [
                    const TextSpan(
                      text: 'Te mandamos un código de 6 dígitos a ',
                    ),
                    TextSpan(
                      text: widget.pendiente.correo,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    TextSpan(text: '. Vence en $minutos minutos.'),
                  ],
                ),
              ),
              const SizedBox(height: 28),
              CampoCodigo(
                controlador: _codigo,
                foco: _foco,
                longitud: _largoCodigo,
                error: _error,
                habilitado: !_ocupado,
                alCambiar: (_) {
                  if (_error != null) setState(() => _error = null);
                },
                alCompletar: (_) => _verificar(),
              ),
              const SizedBox(height: 24),
              ListenableBuilder(
                listenable: _codigo,
                builder: (context, _) => FilledButton(
                  onPressed: _ocupado || _codigo.text.length != _largoCodigo
                      ? null
                      : _verificar,
                  child: _ocupado
                      ? const SizedBox(
                          width: 24,
                          height: 24,
                          child: CircularProgressIndicator(strokeWidth: 3),
                        )
                      : const Text('Verificar'),
                ),
              ),
              const SizedBox(height: 20),
              Wrap(
                alignment: WrapAlignment.center,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text('¿No te llegó?', style: texto.bodySmall),
                  if (_espera > 0)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      child: Semantics(
                        liveRegion: false,
                        child: Text(
                          'Puedes pedir otro en ${_textoEspera(_espera)}',
                          style: texto.bodySmall!.copyWith(
                            color: c.tinta,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    )
                  else
                    TextButton(
                      onPressed: _ocupado ? null : _reenviar,
                      child: const Text('Reenviar código'),
                    ),
                ],
              ),
              TextButton(
                onPressed: _ocupado ? null : widget.alVolver,
                child: const Text('Cambiar correo'),
              ),
              const SizedBox(height: 12),
              Text(
                'Si no lo ves, revisa la carpeta de spam.',
                textAlign: TextAlign.center,
                style: texto.bodySmall,
              ),
              if (ConfigApi.datosFalsos) ...[
                const SizedBox(height: 12),
                Text(
                  'Modo de ejemplo. El código es '
                  '${RepositorioFalso.codigoDeEjemplo}.',
                  textAlign: TextAlign.center,
                  style: texto.bodySmall!.copyWith(color: c.tinta),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
