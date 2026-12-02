import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../modelos/evidencia.dart';
import '../servicios/config_api.dart';

/// Las fotos de un reporte a pantalla completa. Se pasan de lado y se pueden
/// acercar con dos dedos, con doble toque o con la rueda del mouse.
class PantallaVisorFotos extends StatefulWidget {
  const PantallaVisorFotos({super.key, required this.fotos, this.inicial = 0});

  /// En el orden en que se ven en el detalle.
  final List<Evidencia> fotos;

  /// La que se tocó.
  final int inicial;

  /// Abre el visor encima de todo, con un desvanecido en lugar del deslizado.
  static Future<void> abrir(
    BuildContext context, {
    required List<Evidencia> fotos,
    required int inicial,
  }) {
    return Navigator.of(context, rootNavigator: true).push(
      PageRouteBuilder<void>(
        opaque: false,
        pageBuilder: (_, _, _) =>
            PantallaVisorFotos(fotos: fotos, inicial: inicial),
        transitionsBuilder: (_, animacion, _, hijo) =>
            FadeTransition(opacity: animacion, child: hijo),
        transitionDuration: const Duration(milliseconds: 180),
        reverseTransitionDuration: const Duration(milliseconds: 150),
      ),
    );
  }

  @override
  State<PantallaVisorFotos> createState() => _EstadoVisorFotos();
}

class _EstadoVisorFotos extends State<PantallaVisorFotos> {
  late final PageController _paginas = PageController(
    initialPage: widget.inicial,
  );
  late int _actual = widget.inicial;

  // Con la foto acercada, arrastrar mueve la foto y no pasa a la siguiente.
  bool _acercada = false;

  @override
  void dispose() {
    _paginas.dispose();
    super.dispose();
  }

  void _ir(int pagina) {
    if (pagina < 0 || pagina >= widget.fotos.length) return;
    _paginas.animateToPage(
      pagina,
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeOut,
    );
  }

  @override
  Widget build(BuildContext context) {
    final fotos = widget.fotos;
    final foto = fotos[_actual];
    final texto = Theme.of(context).textTheme;
    final contador = [
      if (foto.esDeAtencion) 'Atención',
      if (fotos.length > 1) '${_actual + 1} de ${fotos.length}',
    ].join(' · ');

    return CallbackShortcuts(
      // En computadora: Esc cierra y las flechas pasan de foto.
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): () =>
            Navigator.of(context).maybePop(),
        const SingleActivator(LogicalKeyboardKey.arrowLeft): () =>
            _ir(_actual - 1),
        const SingleActivator(LogicalKeyboardKey.arrowRight): () =>
            _ir(_actual + 1),
      },
      child: Focus(
        autofocus: true,
        child: Scaffold(
          backgroundColor: Colors.black,
          body: Stack(
            fit: StackFit.expand,
            children: [
              PageView.builder(
                controller: _paginas,
                itemCount: fotos.length,
                physics: _acercada
                    ? const NeverScrollableScrollPhysics()
                    : null,
                onPageChanged: (i) => setState(() => _actual = i),
                itemBuilder: (context, i) => _FotoAmpliada(
                  foto: fotos[i],
                  descripcion:
                      '${fotos[i].esDeAtencion ? 'Foto de la atención' : 'Foto del reporte'}, '
                      '${i + 1} de ${fotos.length}',
                  alCambiarAcercamiento: (acercada) {
                    if (i == _actual && acercada != _acercada) {
                      setState(() => _acercada = acercada);
                    }
                  },
                ),
              ),
              SafeArea(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 8, 0),
                  child: Row(
                    children: [
                      if (contador.isNotEmpty)
                        ExcludeSemantics(
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 13,
                              vertical: 6,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.black54,
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: Text(
                              contador,
                              style: texto.labelMedium!.copyWith(
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ),
                      const Spacer(),
                      IconButton.filled(
                        onPressed: () => Navigator.of(context).maybePop(),
                        tooltip: 'Cerrar',
                        style: IconButton.styleFrom(
                          backgroundColor: Colors.black54,
                          foregroundColor: Colors.white,
                          minimumSize: const Size(48, 48),
                        ),
                        icon: const Icon(Icons.close),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Una foto que se puede acercar y mover. Con doble toque alterna entre
/// completa y acercada.
class _FotoAmpliada extends StatefulWidget {
  const _FotoAmpliada({
    required this.foto,
    required this.descripcion,
    required this.alCambiarAcercamiento,
  });

  final Evidencia foto;
  final String descripcion;
  final ValueChanged<bool> alCambiarAcercamiento;

  @override
  State<_FotoAmpliada> createState() => _EstadoFotoAmpliada();
}

class _EstadoFotoAmpliada extends State<_FotoAmpliada>
    with SingleTickerProviderStateMixin {
  static const _acercamientoDoble = 2.5;

  final _transformacion = TransformationController();
  Offset _ultimoToque = Offset.zero;

  @override
  void initState() {
    super.initState();
    _transformacion.addListener(_avisar);
  }

  @override
  void dispose() {
    _transformacion
      ..removeListener(_avisar)
      ..dispose();
    super.dispose();
  }

  bool get _acercada => _transformacion.value.getMaxScaleOnAxis() > 1.01;

  void _avisar() => widget.alCambiarAcercamiento(_acercada);

  void _alternarAcercamiento() {
    if (_acercada) {
      _transformacion.value = Matrix4.identity();
      return;
    }
    // Se acerca hacia el punto que se tocó.
    final punto = _ultimoToque;
    _transformacion.value = Matrix4.identity()
      ..translateByDouble(
        -punto.dx * (_acercamientoDoble - 1),
        -punto.dy * (_acercamientoDoble - 1),
        0,
        1,
      )
      ..scaleByDouble(_acercamientoDoble, _acercamientoDoble, 1, 1);
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      image: true,
      label: widget.descripcion,
      child: GestureDetector(
        onDoubleTapDown: (d) => _ultimoToque = d.localPosition,
        onDoubleTap: _alternarAcercamiento,
        child: InteractiveViewer(
          transformationController: _transformacion,
          minScale: 1,
          maxScale: 5,
          child: Center(
            child: Image.network(
              ConfigApi.archivo(widget.foto.ruta),
              fit: BoxFit.contain,
              excludeFromSemantics: true,
              loadingBuilder: (context, hijo, avance) => avance == null
                  ? hijo
                  : const _MensajeFoto(
                      icono: Icons.hourglass_empty,
                      mensaje: 'Cargando la foto',
                    ),
              errorBuilder: (context, error, pila) => const _MensajeFoto(
                icono: Icons.broken_image_outlined,
                mensaje: 'No se pudo cargar la foto',
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _MensajeFoto extends StatelessWidget {
  const _MensajeFoto({required this.icono, required this.mensaje});

  final IconData icono;
  final String mensaje;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icono, size: 40, color: Colors.white70),
        const SizedBox(height: 8),
        Text(
          mensaje,
          style: Theme.of(context).textTheme.titleSmall!
              .copyWith(color: Colors.white70),
        ),
      ],
    );
  }
}
