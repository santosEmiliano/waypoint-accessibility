import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../tema/colores_waypoint.dart';
import '../tema/tema_waypoint.dart';

/// El código de verificación que llega al correo: una casilla por dígito.
///
/// Por debajo hay un solo campo de texto, que es el que recibe el teclado, el
/// autocompletado del teléfono y el lector de pantalla. Las casillas solo
/// dibujan lo que se va escribiendo.
class CampoCodigo extends StatefulWidget {
  const CampoCodigo({
    super.key,
    required this.controlador,
    this.longitud = 6,
    this.error,
    this.habilitado = true,
    this.foco,
    this.alCambiar,
    this.alCompletar,
  });

  final TextEditingController controlador;

  /// Cuántos dígitos tiene el código.
  final int longitud;

  /// Mensaje que se muestra debajo, con las casillas en rojo.
  final String? error;
  final bool habilitado;

  /// Para devolverle el teclado al campo desde fuera, por ejemplo después de
  /// un error. Si no se pasa, el campo usa uno propio.
  final FocusNode? foco;
  final ValueChanged<String>? alCambiar;

  /// Se llama al escribir el último dígito.
  final ValueChanged<String>? alCompletar;

  @override
  State<CampoCodigo> createState() => _EstadoCampoCodigo();
}

class _EstadoCampoCodigo extends State<CampoCodigo> {
  FocusNode? _propio;

  FocusNode get _foco => widget.foco ?? (_propio ??= FocusNode());

  @override
  void dispose() {
    _propio?.dispose();
    super.dispose();
  }

  void _alCambiar(String texto) {
    widget.alCambiar?.call(texto);
    if (texto.length == widget.longitud) widget.alCompletar?.call(texto);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colores;
    final texto = Theme.of(context).textTheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          label: 'Código de ${widget.longitud} dígitos',
          textField: true,
          child: Stack(
            children: [
              // Lo que se ve: una casilla por dígito.
              ExcludeSemantics(
                child: ListenableBuilder(
                  listenable: Listenable.merge([widget.controlador, _foco]),
                  builder: (context, _) {
                    final escrito = widget.controlador.text;
                    // La casilla que sigue, o la última si ya está completo.
                    final activa = escrito.length.clamp(0, widget.longitud - 1);
                    return Row(
                      children: [
                        for (var i = 0; i < widget.longitud; i++) ...[
                          if (i > 0) const SizedBox(width: 8),
                          Expanded(
                            child: _Casilla(
                              digito: i < escrito.length ? escrito[i] : '',
                              activa: _foco.hasFocus && i == activa,
                              conError: widget.error != null,
                              habilitada: widget.habilitado,
                            ),
                          ),
                        ],
                      ],
                    );
                  },
                ),
              ),
              // El campo de verdad, encima y sin verse.
              Positioned.fill(
                child: TextField(
                  controller: widget.controlador,
                  focusNode: _foco,
                  enabled: widget.habilitado,
                  autofocus: true,
                  keyboardType: TextInputType.number,
                  textInputAction: TextInputAction.done,
                  autofillHints: const [AutofillHints.oneTimeCode],
                  enableInteractiveSelection: false,
                  showCursor: false,
                  cursorColor: Colors.transparent,
                  style: const TextStyle(color: Colors.transparent),
                  inputFormatters: [
                    FilteringTextInputFormatter.digitsOnly,
                    LengthLimitingTextInputFormatter(widget.longitud),
                  ],
                  // Sin bordes ni relleno: los pone el tema de los otros campos y
                  // aquí lo único que se ve son las casillas.
                  decoration: const InputDecoration(
                    isCollapsed: true,
                    filled: false,
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    disabledBorder: InputBorder.none,
                    errorBorder: InputBorder.none,
                    focusedErrorBorder: InputBorder.none,
                    contentPadding: EdgeInsets.zero,
                  ),
                  onChanged: _alCambiar,
                ),
              ),
            ],
          ),
        ),
        if (widget.error case final error?)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Semantics(
              liveRegion: true,
              child: Text(
                error,
                style: texto.bodyMedium!.copyWith(color: c.aviso),
              ),
            ),
          ),
      ],
    );
  }
}

/// Una casilla con su dígito.
class _Casilla extends StatelessWidget {
  const _Casilla({
    required this.digito,
    required this.activa,
    required this.conError,
    required this.habilitada,
  });

  final String digito;
  final bool activa;
  final bool conError;
  final bool habilitada;

  @override
  Widget build(BuildContext context) {
    final c = context.colores;
    final texto = Theme.of(context).textTheme;
    final color = conError
        ? c.aviso
        : activa
        ? c.tinta
        : c.linea;

    return Opacity(
      opacity: habilitada ? 1 : 0.6,
      child: Container(
        // Un poco más alta que un botón, para que se pueda tocar sin errar.
        constraints: const BoxConstraints(minHeight: 64),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: c.placa,
          borderRadius: BorderRadius.circular(TemaWaypoint.radioCampo),
          border: Border.all(color: color, width: activa || conError ? 3 : 2),
        ),
        child: Text(digito, style: texto.headlineMedium),
      ),
    );
  }
}
