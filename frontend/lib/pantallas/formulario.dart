import 'package:flutter/material.dart';

import '../componentes/campo_waypoint.dart';
import '../componentes/estados_carga.dart';
import '../componentes/fotos_formulario.dart';
import '../componentes/selector_categoria.dart';
import '../componentes/tarjeta_ubicacion.dart';
import '../modelos/categoria.dart';
import '../modelos/evidencia.dart';
import '../modelos/reporte.dart';
import '../servicios/dispositivo.dart';
import '../servicios/error_api.dart';
import '../servicios/sesion.dart';
import '../tema/colores_waypoint.dart';
import '../utilidades/validadores.dart';

/// El formulario para reportar una barrera, en dos pasos: "qué pasa" (pide la categoría,
/// título y descripción) y "dónde está" (pide ubicación, referencia y fotos).
///
/// Con [reporte] sirve para editarlo mientras siga en Reportado. Al terminar
/// regresa el reporte guardado, si se cierra sin enviar, regresa null.
class PantallaFormulario extends StatefulWidget {
  const PantallaFormulario({
    super.key,
    required this.sesion,
    this.reporte,
    this.evidencias = const [],
    this.dispositivo,
  });

  final Sesion sesion;
  final Reporte? reporte;

  /// Las fotos que el reporte ya tiene, cuando se edita.
  final List<Evidencia> evidencias;

  /// La cámara, la galería y el GPS. En las pruebas se pasa uno falso.
  final Dispositivo? dispositivo;

  @override
  State<PantallaFormulario> createState() => _EstadoFormulario();
}

class _EstadoFormulario extends State<PantallaFormulario> {
  static const _maximoFotos = 5;

  late final Dispositivo _dispositivo = widget.dispositivo ?? Dispositivo();
  late Future<List<Categoria>> _categorias = _pedirCategorias();

  final _formaPaso1 = GlobalKey<FormState>();
  final _formaPaso2 = GlobalKey<FormState>();
  final _titulo = TextEditingController();
  final _descripcion = TextEditingController();
  final _referencia = TextEditingController();

  int _paso = 1;
  int? _idCategoria;
  EstadoUbicacion _ubicacion = const UbicacionPendiente();
  final List<FotoElegida> _fotos = [];

  bool _enviando = false;

  // Errores que no son de un campo de texto, o que devolvió el servidor.
  String? _errorCategoria;
  String? _errorFotos;
  Map<String, String> _erroresServidor = {};

  bool get _editando => widget.reporte != null;

  int get _totalFotos => widget.evidencias.length + _fotos.length;

  // Un reporte nuevo necesita al menos una foto. Al editar no se exige, para
  // no trabar un cambio de texto si las fotos del reporte no se subieron.
  bool get _faltaFoto => !_editando && _totalFotos == 0;

  @override
  void initState() {
    super.initState();
    final r = widget.reporte;
    if (r != null) {
      _titulo.text = r.titulo;
      _descripcion.text = r.descripcion;
      _referencia.text = r.ubicacion;
      _idCategoria = r.categoria.id;
      if (r.latitud != null && r.longitud != null) {
        _ubicacion = UbicacionTomada(
          Ubicacion(latitud: r.latitud!, longitud: r.longitud!),
          guardada: true,
        );
      }
    }
  }

  @override
  void dispose() {
    _titulo.dispose();
    _descripcion.dispose();
    _referencia.dispose();
    super.dispose();
  }

  Future<List<Categoria>> _pedirCategorias() async {
    final lista = [...await widget.sesion.repositorio.listarCategorias()];
    // "Otro" siempre al final.
    lista.sort((a, b) {
      if (a.nombre == 'Otro') return 1;
      if (b.nombre == 'Otro') return -1;
      return 0;
    });
    return lista;
  }

  // Si se escribió o eligió algo, cerrar debe preguntar antes de perderlo.
  bool get _hayCambios {
    final r = widget.reporte;
    if (r == null) {
      return _idCategoria != null ||
          _titulo.text.trim().isNotEmpty ||
          _descripcion.text.trim().isNotEmpty ||
          _referencia.text.trim().isNotEmpty ||
          _fotos.isNotEmpty;
    }
    return _idCategoria != r.categoria.id ||
        _titulo.text.trim() != r.titulo ||
        _descripcion.text.trim() != r.descripcion ||
        _referencia.text.trim() != r.ubicacion ||
        _fotos.isNotEmpty ||
        (_ubicacion is UbicacionTomada &&
            !(_ubicacion as UbicacionTomada).guardada);
  }

  // Pasos

  void _continuar() {
    final textosBien = _formaPaso1.currentState!.validate();
    setState(() {
      _errorCategoria = _idCategoria == null ? 'Elige una categoría' : null;
    });
    if (!textosBien || _idCategoria == null) return;

    setState(() => _paso = 2);
    // Al reportar, la ubicación se toma sola al llegar al paso 2.
    if (_ubicacion is UbicacionPendiente && !_editando) _tomarUbicacion();
  }

  void _regresar() => setState(() => _paso = 1);

  // Ubicación y fotos

  Future<void> _tomarUbicacion() async {
    setState(() => _ubicacion = const UbicacionBuscando());
    EstadoUbicacion nuevo;
    try {
      nuevo = UbicacionTomada(await _dispositivo.tomarUbicacion());
    } on ErrorUbicacion catch (e) {
      nuevo = UbicacionFallida(e);
    }
    if (mounted) setState(() => _ubicacion = nuevo);
  }

  Future<void> _agregarFotos(Future<List<FotoElegida>> Function() pedir) async {
    try {
      final nuevas = await pedir();
      if (!mounted || nuevas.isEmpty) return;
      setState(() {
        _fotos.addAll(nuevas.take(_maximoFotos - _totalFotos));
        _errorFotos = null;
      });
    } catch (_) {
      // Por ejemplo, si se negó el permiso de la cámara.
      if (!mounted) return;
      _avisar('No se pudo abrir. Revisa los permisos de Waypoint en Ajustes.');
    }
  }

  void _tomarFoto() => _agregarFotos(() async {
    final foto = await _dispositivo.tomarFoto();
    return [?foto];
  });

  void _elegirDeGaleria() => _agregarFotos(
    () => _dispositivo.elegirFotos(limite: _maximoFotos - _totalFotos),
  );

  void _quitarFoto(int i) => setState(() => _fotos.removeAt(i));

  // Envío

  Future<void> _enviar() async {
    final referenciaBien = _formaPaso2.currentState!.validate();
    setState(() {
      _errorFotos = _faltaFoto ? 'Agrega al menos una foto' : null;
    });
    if (!referenciaBien || _faltaFoto) return;

    final repositorio = widget.sesion.repositorio;
    final ubicacion = switch (_ubicacion) {
      UbicacionTomada(:final ubicacion) => ubicacion,
      _ => null,
    };
    // La API acepta hasta 6 decimales.
    double? redondear(double? v) =>
        v == null ? null : double.parse(v.toStringAsFixed(6));

    setState(() {
      _enviando = true;
      _erroresServidor = {};
    });

    final Reporte guardado;
    try {
      guardado = _editando
          ? await repositorio.editarReporte(
              widget.reporte!.id,
              titulo: _titulo.text.trim(),
              descripcion: _descripcion.text.trim(),
              idCategoria: _idCategoria!,
              ubicacion: _referencia.text.trim(),
              latitud: redondear(ubicacion?.latitud),
              longitud: redondear(ubicacion?.longitud),
            )
          : await repositorio.crearReporte(
              titulo: _titulo.text.trim(),
              descripcion: _descripcion.text.trim(),
              idCategoria: _idCategoria!,
              ubicacion: _referencia.text.trim(),
              latitud: redondear(ubicacion?.latitud),
              longitud: redondear(ubicacion?.longitud),
            );
    } on ErrorApi catch (e) {
      if (!mounted) return;
      setState(() {
        _enviando = false;
        _erroresServidor = e.campos;
        _errorCategoria = e.campos['id_categoria'];
        // Si el problema es de un campo del paso 1, se regresa a él.
        if (e.campos.containsKey('titulo_reporte') ||
            e.campos.containsKey('descripcion_reporte') ||
            e.campos.containsKey('id_categoria')) {
          _paso = 1;
        }
      });
      if (e.campos.isEmpty) _avisar(e.mensaje);
      return;
    }

    // Con el reporte ya guardado se suben las fotos, una por petición.
    var fallidas = 0;
    for (final foto in _fotos) {
      try {
        await repositorio.subirEvidencia(guardado.id, foto.bytes, foto.nombre);
      } on ErrorApi {
        fallidas++;
      }
    }

    widget.sesion.avisarCambio();
    if (!mounted) return;
    _avisar(switch (fallidas) {
      0 => _editando ? 'Se guardaron los cambios' : 'Se envió tu reporte',
      1 => 'El reporte se guardó, pero una foto no se pudo subir',
      _ => 'El reporte se guardó, pero $fallidas fotos no se pudieron subir',
    });
    Navigator.of(context).pop(guardado);
  }

  void _avisar(String mensaje) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(mensaje)));
  }

  Future<void> _cerrar() async {
    if (_enviando) return;
    if (!_hayCambios || await _confirmarCierre()) {
      if (mounted) Navigator.of(context).pop();
    }
  }

  Future<bool> _confirmarCierre() async {
    final salir = await showModalBottomSheet<bool>(
      context: context,
      // Sin la hoja subiendo desde abajo si se pidió menos movimiento.
      sheetAnimationStyle: MediaQuery.disableAnimationsOf(context)
          ? AnimationStyle.noAnimation
          : null,
      useRootNavigator: true,
      showDragHandle: true,
      builder: (context) => _HojaCerrar(editando: _editando),
    );
    return salir ?? false;
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colores;
    final sinMovimiento = MediaQuery.disableAnimationsOf(context);

    // El gesto de atrás y el botón del sistema también preguntan.
    return PopScope(
      canPop: !_enviando && !_hayCambios,
      onPopInvokedWithResult: (salio, _) {
        if (!salio) _cerrar();
      },
      child: Scaffold(
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 640),
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
                    child: _Encabezado(paso: _paso, alCerrar: _cerrar),
                  ),
                  Expanded(
                    child: AnimatedSwitcher(
                      duration: sinMovimiento
                          ? Duration.zero
                          : const Duration(milliseconds: 260),
                      transitionBuilder: (hijo, animacion) {
                        // El paso nuevo entra del lado hacia el que se avanza.
                        final esPaso2 = hijo.key == const ValueKey(2);
                        final desde = Offset(esPaso2 ? 0.15 : -0.15, 0);
                        return FadeTransition(
                          opacity: animacion,
                          child: SlideTransition(
                            position: Tween(
                              begin: desde,
                              end: Offset.zero,
                            ).animate(animacion),
                            child: hijo,
                          ),
                        );
                      },
                      child: _paso == 1 ? _paso1() : _paso2(),
                    ),
                  ),
                  DecoratedBox(
                    decoration: BoxDecoration(
                      border: Border(top: BorderSide(color: c.linea)),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(20, 14, 20, 14),
                      child: _paso == 1 ? _botonesPaso1() : _botonesPaso2(),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _desplazable({required Key key, required Widget hijo}) {
    return SingleChildScrollView(
      key: key,
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: const EdgeInsets.fromLTRB(20, 24, 20, 32),
      child: hijo,
    );
  }

  Widget _titular(String texto) => Semantics(
    header: true,
    child: Text(texto, style: Theme.of(context).textTheme.headlineLarge),
  );

  Widget _paso1() {
    return _desplazable(
      key: const ValueKey(1),
      hijo: Form(
        key: _formaPaso1,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _titular(
              _editando ? 'Edita tu reporte' : '¿Qué barrera encontraste?',
            ),
            const SizedBox(height: 24),
            FutureBuilder<List<Categoria>>(
              future: _categorias,
              builder: (context, estado) {
                if (estado.hasError) {
                  return SizedBox(
                    height: 260,
                    child: ErrorWaypoint(
                      mensaje: ErrorWaypoint.mensajeDe(
                        estado.error,
                        porDefecto: 'No se pudieron cargar las categorías.',
                      ),
                      alReintentar: () => setState(() {
                        _categorias = _pedirCategorias();
                      }),
                    ),
                  );
                }
                final categorias = estado.data;
                if (categorias == null) {
                  return const SizedBox(
                    height: 260,
                    child: CargandoWaypoint(mensaje: 'Cargando las categorías'),
                  );
                }
                return Semantics(
                  label: 'Categoría',
                  child: SelectorCategoria(
                    categorias: categorias,
                    elegida: _idCategoria,
                    error: _errorCategoria,
                    alElegir: (categoria) => setState(() {
                      _idCategoria = categoria.id;
                      _errorCategoria = null;
                    }),
                  ),
                );
              },
            ),
            const SizedBox(height: 28),
            CampoWaypoint(
              etiqueta: 'Título corto',
              controlador: _titulo,
              pista: 'Por ejemplo: Rampa bloqueada por jardinera',
              mayusculas: TextCapitalization.sentences,
              validador: validarTitulo,
              errorServidor: _erroresServidor['titulo_reporte'],
              alCambiar: (_) => setState(() {}),
            ),
            const SizedBox(height: 24),
            CampoWaypoint(
              etiqueta: 'Describe el problema',
              controlador: _descripcion,
              pista:
                  'Qué impide el paso y a quién afecta. Si puedes, da medidas: '
                  'alto del escalón, ancho de la puerta.',
              mayusculas: TextCapitalization.sentences,
              lineas: 4,
              validador: validarDescripcion,
              errorServidor: _erroresServidor['descripcion_reporte'],
              alCambiar: (_) => setState(() {}),
            ),
          ],
        ),
      ),
    );
  }

  Widget _paso2() {
    final texto = Theme.of(context).textTheme;
    final c = context.colores;
    final lleno = _totalFotos >= _maximoFotos;

    return _desplazable(
      key: const ValueKey(2),
      hijo: Form(
        key: _formaPaso2,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _titular('¿Dónde está?'),
            const SizedBox(height: 24),
            TarjetaUbicacion(
              estado: _ubicacion,
              alTomar: _tomarUbicacion,
              alAbrirAjustes: _dispositivo.abrirAjustes,
            ),
            const SizedBox(height: 24),
            CampoWaypoint(
              etiqueta: 'Referencia del lugar',
              controlador: _referencia,
              pista: 'Por ejemplo: Edificio 3, acceso norte',
              mayusculas: TextCapitalization.sentences,
              accion: TextInputAction.done,
              validador: validarReferencia,
              errorServidor: _erroresServidor['ubicacion_reporte'],
              alCambiar: (_) => setState(() {}),
            ),
            const SizedBox(height: 28),
            Semantics(
              header: true,
              child: Text('Fotos', style: texto.titleLarge),
            ),
            const SizedBox(height: 8),
            Text(switch ((_editando, widget.evidencias.isNotEmpty)) {
              (true, true) =>
                'Puedes agregar más. Las que ya enviaste no se pueden quitar.',
              (true, false) =>
                'Puedes agregar fotos. La primera será la portada del reporte.',
              _ =>
                'Agrega al menos una. La primera será la portada del reporte.',
            }, style: texto.bodyMedium!.copyWith(color: c.tinta2)),
            const SizedBox(height: 16),
            Row(
              children: [
                if (_dispositivo.tieneCamara) ...[
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: lleno || _enviando ? null : _tomarFoto,
                      icon: const Icon(Icons.photo_camera_outlined),
                      label: const Text('Tomar foto'),
                    ),
                  ),
                  const SizedBox(width: 12),
                ],
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: lleno || _enviando ? null : _elegirDeGaleria,
                    icon: const Icon(Icons.image_outlined),
                    label: const Text('Galería'),
                  ),
                ),
              ],
            ),
            if (lleno) ...[
              const SizedBox(height: 8),
              Text(
                'Llegaste al máximo de $_maximoFotos fotos.',
                style: texto.bodySmall!.copyWith(color: c.tinta2),
              ),
            ],
            if (_errorFotos case final mensaje?) ...[
              const SizedBox(height: 8),
              Text(mensaje, style: texto.bodySmall!.copyWith(color: c.aviso)),
            ],
            if (_totalFotos > 0) ...[
              const SizedBox(height: 16),
              FotosFormulario(
                enviadas: widget.evidencias,
                nuevas: _fotos,
                alQuitar: _quitarFoto,
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _botonesPaso1() {
    return SizedBox(
      width: double.infinity,
      child: FilledButton(
        onPressed: _continuar,
        child: const Text('Continuar'),
      ),
    );
  }

  Widget _botonesPaso2() {
    return Row(
      children: [
        OutlinedButton(
          onPressed: _enviando ? null : _regresar,
          style: OutlinedButton.styleFrom(minimumSize: const Size(110, 56)),
          child: const Text('Atrás'),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: FilledButton(
            onPressed: _enviando ? null : _enviar,
            child: _enviando
                ? Semantics(
                    label: 'Enviando',
                    child: const SizedBox.square(
                      dimension: 24,
                      child: CircularProgressIndicator(strokeWidth: 3),
                    ),
                  )
                : Text(_editando ? 'Guardar cambios' : 'Enviar reporte'),
          ),
        ),
      ],
    );
  }
}

/// El botón de cerrar y los dos pasos con su línea.
class _Encabezado extends StatelessWidget {
  const _Encabezado({required this.paso, required this.alCerrar});

  final int paso;
  final VoidCallback alCerrar;

  @override
  Widget build(BuildContext context) {
    final c = context.colores;
    return Row(
      children: [
        Tooltip(
          message: 'Cerrar sin enviar',
          child: Material(
            color: c.placa,
            shape: CircleBorder(side: BorderSide(color: c.linea, width: 2)),
            child: InkWell(
              onTap: alCerrar,
              customBorder: const CircleBorder(),
              child: SizedBox.square(
                dimension: 48,
                child: Icon(Icons.close, size: 26, color: c.tinta),
              ),
            ),
          ),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Semantics(
            label:
                'Paso $paso de 2, ${paso == 1 ? 'Qué pasa' : 'Dónde y fotos'}',
            excludeSemantics: true,
            child: LayoutBuilder(
              builder: (context, medidas) {
                final primero = _Paso(
                  texto: 'Qué pasa',
                  estado: paso == 1 ? 0 : -1,
                );
                final segundo = _Paso(
                  texto: 'Dónde y fotos',
                  estado: paso == 2 ? 0 : 1,
                );
                final linea = Container(
                  height: paso == 2 ? 4 : 2,
                  margin: const EdgeInsets.symmetric(horizontal: 10),
                  color: paso == 2 ? c.tinta : c.linea2,
                );
                // Si los dos nombres caben en una línea, van completos y la
                // línea toma lo que sobra. Con letra grande o pantalla
                // angosta, se parten en dos líneas.
                final caben =
                    _Paso.ancho(context, 'Qué pasa') +
                        _Paso.ancho(context, 'Dónde y fotos') +
                        44 <=
                    medidas.maxWidth;
                return Row(
                  children: caben
                      ? [primero, Expanded(child: linea), segundo]
                      : [
                          Flexible(flex: 3, child: primero),
                          Expanded(flex: 2, child: linea),
                          Flexible(flex: 3, child: segundo),
                        ],
                );
              },
            ),
          ),
        ),
      ],
    );
  }
}

/// Un paso del encabezado: -1 hecho, 0 el actual, 1 pendiente.
class _Paso extends StatelessWidget {
  const _Paso({required this.texto, required this.estado});

  final String texto;
  final int estado;

  /// Lo que mide el paso completo en una línea (círculo, espacio y nombre).
  static double ancho(BuildContext context, String texto) {
    final pintor = TextPainter(
      text: TextSpan(
        text: texto,
        style: Theme.of(context).textTheme.labelMedium,
      ),
      textDirection: TextDirection.ltr,
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    )..layout();
    final ancho = 18 + 8 + pintor.width;
    pintor.dispose();
    return ancho;
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colores;
    final estilo = Theme.of(context).textTheme.labelMedium!;
    final circulo = switch (estado) {
      -1 => BoxDecoration(color: c.tinta, shape: BoxShape.circle),
      0 => BoxDecoration(
        color: c.guia,
        shape: BoxShape.circle,
        border: Border.all(color: c.sobreGuia, width: 2.5),
      ),
      _ => BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: c.linea2, width: 2.5),
      ),
    };
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(width: 18, height: 18, decoration: circulo),
        const SizedBox(width: 8),
        Flexible(
          child: Text(
            texto,
            style: estilo.copyWith(color: estado == 1 ? c.tinta2 : c.tinta),
          ),
        ),
      ],
    );
  }
}

/// Pregunta antes de cerrar el formulario con cambios.
class _HojaCerrar extends StatelessWidget {
  const _HojaCerrar({required this.editando});

  final bool editando;

  @override
  Widget build(BuildContext context) {
    final texto = Theme.of(context).textTheme;
    final c = context.colores;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              header: true,
              child: Text(
                editando ? '¿Salir sin guardar?' : '¿Cerrar sin enviar?',
                style: texto.headlineMedium,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              editando
                  ? 'Los cambios que hiciste se van a perder.'
                  : 'Se va a perder lo que escribiste y las fotos.',
              style: texto.bodyMedium!.copyWith(color: c.tinta2),
            ),
            const SizedBox(height: 20),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Seguir aquí'),
            ),
            const SizedBox(height: 12),
            OutlinedButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: Text(editando ? 'Salir sin guardar' : 'Cerrar sin enviar'),
            ),
          ],
        ),
      ),
    );
  }
}
