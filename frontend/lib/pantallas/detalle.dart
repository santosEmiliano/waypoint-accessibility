import 'package:flutter/material.dart';

import '../componentes/campo_waypoint.dart';
import '../componentes/estados_carga.dart';
import '../componentes/panel_operador.dart';
import '../componentes/recorrido_vertical.dart';
import '../modelos/estado.dart';
import '../modelos/evidencia.dart';
import '../modelos/movimiento.dart';
import '../modelos/reporte.dart';
import '../servicios/config_api.dart';
import '../servicios/dispositivo.dart';
import '../servicios/error_api.dart';
import '../servicios/sesion.dart';
import '../tema/colores_waypoint.dart';
import '../utilidades/fechas.dart';
import '../utilidades/iconos_categoria.dart';
import '../utilidades/recorrido.dart';
import '../utilidades/validadores.dart';
import 'formulario.dart';
import 'visor_fotos.dart';

/// Página del detalle de un reporte, sus fotos, sus datos y el recorrido con el
/// historial de sus estados. Para el usuario también es el seguimiento de su reporte.
class PantallaDetalle extends StatefulWidget {
  const PantallaDetalle({
    super.key,
    required this.sesion,
    required this.idReporte,
    this.dispositivo,
  });

  final Sesion sesion;
  final int idReporte;

  /// La cámara del operador para la foto de la atención. Las pruebas pasan
  /// uno falso.
  final Dispositivo? dispositivo;

  @override
  State<PantallaDetalle> createState() => _EstadoPantallaDetalle();
}

// Todo lo que la pantalla necesita, pedido de una vez.
class _Datos {
  const _Datos(this.reporte, this.evidencias, this.historial, this.estados);

  final Reporte reporte;
  final List<Evidencia> evidencias;
  final List<Movimiento> historial;
  final List<Estado> estados;
}

class _EstadoPantallaDetalle extends State<PantallaDetalle> {
  late Future<_Datos> _carga = _cargar();
  late final Dispositivo _dispositivo = widget.dispositivo ?? Dispositivo();

  @override
  void initState() {
    super.initState();
    // Cada vez que cambia algo (el botón Actualizar, agitar el teléfono, volver
    // la conexión o una acción de este mismo detalle) se vuelve a pedir.
    widget.sesion.cambiosReportes.addListener(_recargar);
  }

  @override
  void dispose() {
    widget.sesion.cambiosReportes.removeListener(_recargar);
    super.dispose();
  }

  Future<_Datos> _cargar() async {
    final repositorio = widget.sesion.repositorio;
    final id = widget.idReporte;
    // Future.wait avisa con el primer error, así se ve el mensaje de la API.
    final r = await Future.wait<Object>([
      repositorio.obtenerReporte(id),
      repositorio.listarEvidencias(id),
      repositorio.obtenerHistorial(id),
      repositorio.listarEstados(),
    ], eagerError: true);
    return _Datos(
      r[0] as Reporte,
      r[1] as List<Evidencia>,
      r[2] as List<Movimiento>,
      r[3] as List<Estado>,
    );
  }

  Future<void> _recargar() async {
    final carga = _cargar();
    setState(() {
      _carga = carga;
    });
    try {
      await carga;
    } catch (_) {
      // El error ya lo muestra el FutureBuilder.
    }
  }

  // El formulario se abre encima del dock, igual que al reportar.
  // Al guardar, el formulario avisa el cambio y con eso se recarga el detalle.
  Future<void> _editar(_Datos datos) async {
    await Navigator.of(context, rootNavigator: true).push<Reporte>(
      MaterialPageRoute(
        builder: (_) => PantallaFormulario(
          sesion: widget.sesion,
          reporte: datos.reporte,
          evidencias: datos.evidencias.where((e) => !e.esDeAtencion).toList(),
        ),
      ),
    );
  }

  Future<void> _cancelar(Reporte reporte) async {
    final cancelado = await showModalBottomSheet<bool>(
      context: context,
      // Sin la hoja subiendo desde abajo si se pidió menos movimiento.
      sheetAnimationStyle: MediaQuery.disableAnimationsOf(context)
          ? AnimationStyle.noAnimation
          : null,
      useRootNavigator: true,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _HojaCancelar(sesion: widget.sesion, reporte: reporte),
    );
    if (cancelado != true || !mounted) return;
    // El aviso también recarga este detalle.
    widget.sesion.avisarCambio();
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(content: Text('Se canceló el reporte')));
  }

  // Después de cada acción del operador se avisa el cambio: se vuelve a pedir
  // el reporte, la bandeja y el listado.
  void _alCambiarOperador(String aviso) {
    widget.sesion.avisarCambio();
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(aviso)));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Stack(
        children: [
          FutureBuilder<_Datos>(
            future: _carga,
            builder: (context, estado) {
              if (estado.hasError) {
                return SafeArea(
                  child: ErrorWaypoint(
                    mensaje: ErrorWaypoint.mensajeDe(
                      estado.error,
                      porDefecto: 'No se pudo cargar el reporte.',
                    ),
                    alReintentar: _recargar,
                  ),
                );
              }
              final datos = estado.data;
              if (datos == null) {
                return const SafeArea(
                  child: CargandoWaypoint(mensaje: 'Cargando el reporte'),
                );
              }
              return _Contenido(
                datos: datos,
                idYo: widget.sesion.usuario?.id,
                alRecargar: _recargar,
                alEditar: () => _editar(datos),
                alCancelar: () => _cancelar(datos.reporte),
                panelOperador:
                    (widget.sesion.usuario?.esOperador ?? false) &&
                        PanelOperador.aplica(datos.reporte, datos.estados)
                    ? PanelOperador(
                        // Se arma de nuevo con cada carga para que no se
                        // quede con lo escrito de un estado anterior.
                        key: ObjectKey(datos),
                        sesion: widget.sesion,
                        dispositivo: _dispositivo,
                        reporte: datos.reporte,
                        evidencias: datos.evidencias,
                        historial: datos.historial,
                        estados: datos.estados,
                        alCambiar: _alCambiarOperador,
                      )
                    : null,
              );
            },
          ),
          const _BotonVolver(),
        ],
      ),
    );
  }
}

class _BotonVolver extends StatelessWidget {
  const _BotonVolver();

  @override
  Widget build(BuildContext context) {
    final c = context.colores;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 0, 0),
        child: Tooltip(
          message: 'Volver',
          child: Material(
            color: c.placa,
            shape: const CircleBorder(),
            elevation: 4,
            shadowColor: Colors.black54,
            child: InkWell(
              onTap: () => Navigator.of(context).maybePop(),
              customBorder: const CircleBorder(),
              child: SizedBox.square(
                dimension: 48,
                child: Icon(Icons.chevron_left, size: 30, color: c.tinta),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Contenido extends StatefulWidget {
  const _Contenido({
    required this.datos,
    required this.idYo,
    required this.alRecargar,
    required this.alEditar,
    required this.alCancelar,
    this.panelOperador,
  });

  final _Datos datos;
  final int? idYo;
  final Future<void> Function() alRecargar;
  final VoidCallback alEditar;
  final VoidCallback alCancelar;
  final Widget? panelOperador;

  @override
  State<_Contenido> createState() => _EstadoContenido();
}

class _EstadoContenido extends State<_Contenido> {
  static const _altoFoto = 190.0;

  // Cuánto sube la hoja sobre la foto.
  static const _solape = 24.0;

  final _desplazamiento = ScrollController();

  // Si ya se bajó más allá de la foto, arriba aparece una franja para que el
  // texto no pase por debajo de la hora ni del botón de volver.
  bool _pasoLaFoto = false;

  @override
  void initState() {
    super.initState();
    _desplazamiento.addListener(() {
      final paso = _desplazamiento.offset > _altoFoto - 40;
      if (paso != _pasoLaFoto) setState(() => _pasoLaFoto = paso);
    });
  }

  @override
  void dispose() {
    _desplazamiento.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colores;
    final medios = MediaQuery.of(context);
    final arriba = medios.padding.top;
    final sinMovimiento = MediaQuery.disableAnimationsOf(context);

    return LayoutBuilder(
      builder: (context, medidas) {
        final lado = ((medidas.maxWidth - 600) / 2).clamp(0.0, double.infinity);
        return Stack(
          children: [
            RefreshIndicator(
              onRefresh: widget.alRecargar,
              edgeOffset: arriba,
              child: CustomScrollView(
                controller: _desplazamiento,
                physics: const AlwaysScrollableScrollPhysics(),
                slivers: [
                  SliverToBoxAdapter(
                    child: SizedBox(
                      height: arriba + _altoFoto + _solape,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          _Fotos(evidencias: widget.datos.evidencias),
                          // El borde redondeado de la hoja, encima de la foto.
                          Positioned(
                            left: 0,
                            right: 0,
                            bottom: 0,
                            height: _solape,
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                color: c.suelo,
                                borderRadius: const BorderRadius.vertical(
                                  top: Radius.circular(_solape),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: EdgeInsets.fromLTRB(
                        20 + lado,
                        0,
                        20 + lado,
                        24 + medios.padding.bottom,
                      ),
                      child: _Hoja(
                        datos: widget.datos,
                        idYo: widget.idYo,
                        alEditar: widget.alEditar,
                        alCancelar: widget.alCancelar,
                        panelOperador: widget.panelOperador,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            IgnorePointer(
              child: AnimatedOpacity(
                opacity: _pasoLaFoto ? 1 : 0,
                duration: sinMovimiento
                    ? Duration.zero
                    : const Duration(milliseconds: 160),
                child: Container(
                  height: arriba + 64,
                  decoration: BoxDecoration(
                    color: c.suelo,
                    border: Border(bottom: BorderSide(color: c.linea)),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _Hoja extends StatelessWidget {
  const _Hoja({
    required this.datos,
    required this.idYo,
    required this.alEditar,
    required this.alCancelar,
    this.panelOperador,
  });

  final _Datos datos;
  final int? idYo;
  final VoidCallback alEditar;
  final VoidCallback alCancelar;
  final Widget? panelOperador;

  // El aviso de por qué ya no se puede editar. Solo lo ve quien lo reportó.
  String? get _avisoEdicion {
    final r = datos.reporte;
    if (r.cancelado || r.usuario.id != idYo || r.estado.orden == 1) return null;
    final ultimo = datos.estados.fold<int>(
      0,
      (m, e) => e.orden > m ? e.orden : m,
    );
    if (r.estado.orden == ultimo) {
      return 'Ya no se puede editar porque ya se resolvió.';
    }
    return 'Ya no se puede editar porque está ${r.estado.nombre.toLowerCase()}.';
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colores;
    final texto = Theme.of(context).textTheme;
    final r = datos.reporte;
    final aviso = _avisoEdicion;
    final esMio = r.usuario.id == idYo;
    // Solo quien lo reportó, y solo mientras nadie lo ha empezado a revisar.
    final editable = esMio && !r.cancelado && r.estado.orden == 1;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(iconoDeCategoria(r.categoria), size: 22, color: c.tinta2),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                r.categoria.nombre,
                style: texto.labelMedium!.copyWith(color: c.tinta2),
              ),
            ),
            Text(
              'Reporte ${r.id}',
              style: texto.labelMedium!.copyWith(color: c.tinta2),
            ),
          ],
        ),
        const SizedBox(height: 14),
        Semantics(
          header: true,
          child: Text(r.titulo, style: texto.headlineLarge),
        ),
        const SizedBox(height: 18),
        _Ubicacion(reporte: r),
        if (!esMio) ...[
          const SizedBox(height: 10),
          _Dato(
            icono: Icons.person_outline,
            texto:
                'Lo reportó ${r.usuario.nombre} el ${fechaCorta(r.creacion)}',
          ),
        ],
        const SizedBox(height: 18),
        Text(r.descripcion, style: texto.bodyLarge),
        if (aviso != null) ...[
          const SizedBox(height: 18),
          _Dato(icono: Icons.lock_outline, texto: aviso),
        ],
        if (editable) ...[
          const SizedBox(height: 22),
          _Dato(
            icono: Icons.edit_note,
            texto: 'Puedes editarlo o cancelarlo mientras nadie lo empiece a revisar.',
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: alEditar,
                  icon: const Icon(Icons.edit_outlined),
                  label: const Text('Editar'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: alCancelar,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: c.aviso,
                    side: BorderSide(color: c.aviso, width: 2),
                  ),
                  icon: const Icon(Icons.block),
                  label: const Text('Cancelar'),
                ),
              ),
            ],
          ),
        ],
        if (panelOperador case final panel?) ...[
          const SizedBox(height: 24),
          panel,
        ],
        const SizedBox(height: 28),
        Semantics(
          header: true,
          child: Text('Recorrido', style: texto.titleLarge),
        ),
        const SizedBox(height: 18),
        RecorridoVertical(
          paradas: armarRecorrido(
            estados: datos.estados,
            reporte: r,
            historial: datos.historial,
            idYo: idYo,
          ),
        ),
      ],
    );
  }
}

class _Ubicacion extends StatelessWidget {
  const _Ubicacion({required this.reporte});

  final Reporte reporte;

  static String _coordenada(double valor) =>
      valor.toStringAsFixed(4).replaceFirst('-', '−');

  @override
  Widget build(BuildContext context) {
    final c = context.colores;
    final texto = Theme.of(context).textTheme;
    final lat = reporte.latitud;
    final lon = reporte.longitud;

    return MergeSemantics(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: Icon(Icons.place_outlined, size: 24, color: c.tinta),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(reporte.ubicacion, style: texto.titleMedium),
                if (lat != null && lon != null) ...[
                  const SizedBox(height: 4),
                  Text(
                    '${_coordenada(lat)}, ${_coordenada(lon)}',
                    style: texto.bodyMedium!.copyWith(
                      color: c.tinta2,
                      letterSpacing: 0.6,
                    ),
                    semanticsLabel:
                        'Coordenadas ${lat.toStringAsFixed(4)}, ${lon.toStringAsFixed(4)}',
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// Un renglón con un ícono pequeño y un texto de apoyo.
class _Dato extends StatelessWidget {
  const _Dato({required this.icono, required this.texto});

  final IconData icono;
  final String texto;

  @override
  Widget build(BuildContext context) {
    final c = context.colores;
    final estilo = Theme.of(context).textTheme.bodyMedium!
        .copyWith(color: c.tinta2);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ExcludeSemantics(child: Icon(icono, size: 20, color: c.tinta2)),
        const SizedBox(width: 12),
        Expanded(child: Text(texto, style: estilo)),
      ],
    );
  }
}

/// Las fotos del reporte con todo su ancho, se pasan haciendo swipe al lado.
/// Primero van las del reporte y después las de la atención. Al tocar una se
/// abre a pantalla completa.
class _Fotos extends StatefulWidget {
  const _Fotos({required this.evidencias});

  final List<Evidencia> evidencias;

  @override
  State<_Fotos> createState() => _EstadoFotos();
}

class _EstadoFotos extends State<_Fotos> {
  int _actual = 0;

  @override
  Widget build(BuildContext context) {
    final c = context.colores;
    final texto = Theme.of(context).textTheme;
    // Se ordenan en cada build para que, al recargar el reporte, aparezcan las
    // fotos nuevas.
    final fotos = [
      ...widget.evidencias.where((e) => !e.esDeAtencion),
      ...widget.evidencias.where((e) => e.esDeAtencion),
    ];

    if (fotos.isEmpty) {
      return const _FotoVacia(mensaje: 'Este reporte no tiene fotos');
    }

    return Stack(
      fit: StackFit.expand,
      children: [
        PageView.builder(
          itemCount: fotos.length,
          onPageChanged: (i) => setState(() => _actual = i),
          itemBuilder: (context, i) {
            final foto = fotos[i];
            final tipo = foto.esDeAtencion
                ? 'Foto de la atención'
                : 'Foto del reporte';
            void abrir() =>
                PantallaVisorFotos.abrir(context, fotos: fotos, inicial: i);
            return Semantics(
              image: true,
              button: true,
              label: '$tipo, ${i + 1} de ${fotos.length}',
              hint: 'Toca para verla en grande',
              onTap: abrir,
              excludeSemantics: true,
              child: GestureDetector(
                onTap: abrir,
                child: Image.network(
                  ConfigApi.archivo(foto.ruta),
                  fit: BoxFit.cover,
                  loadingBuilder: (context, hijo, avance) => avance == null
                      ? hijo
                      : const _FotoVacia(mensaje: 'Cargando la foto'),
                  errorBuilder: (context, error, pila) =>
                      const _FotoVacia(mensaje: 'No se pudo cargar la foto'),
                ),
              ),
            );
          },
        ),
        if (fotos.length > 1 || fotos[_actual].esDeAtencion)
          SafeArea(
            child: Align(
              alignment: Alignment.topRight,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(0, 14, 16, 0),
                child: ExcludeSemantics(
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 13,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: c.placa,
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(
                      [
                        if (fotos[_actual].esDeAtencion) 'Atención',
                        if (fotos.length > 1)
                          '${_actual + 1} de ${fotos.length}',
                      ].join(' · '),
                      style: texto.labelMedium,
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _FotoVacia extends StatelessWidget {
  const _FotoVacia({required this.mensaje});

  final String mensaje;

  @override
  Widget build(BuildContext context) {
    final c = context.colores;
    final texto = Theme.of(context).textTheme;
    return CustomPaint(
      painter: _PintorRayas(fondo: c.placa2, raya: c.linea),
      child: SafeArea(
        // Se deja espacio abajo para la hoja que sube encima.
        minimum: const EdgeInsets.only(bottom: 24),
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.image_outlined, size: 40, color: c.tinta2),
              const SizedBox(height: 8),
              Text(mensaje, style: texto.titleSmall!.copyWith(color: c.tinta2)),
            ],
          ),
        ),
      ),
    );
  }
}

// Fondo con rayas diagonales para cuando no hay foto.
class _PintorRayas extends CustomPainter {
  const _PintorRayas({required this.fondo, required this.raya});

  final Color fondo;
  final Color raya;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = fondo);
    final pincel = Paint()
      ..color = raya
      ..strokeWidth = 1.2;
    for (var x = -size.height; x < size.width; x += 18) {
      canvas.drawLine(
        Offset(x, size.height),
        Offset(x + size.height, 0),
        pincel,
      );
    }
  }

  @override
  bool shouldRepaint(_PintorRayas anterior) =>
      anterior.fondo != fondo || anterior.raya != raya;
}

/// Pide la razón (opcional) y cancela el reporte. Regresa true si se canceló.
class _HojaCancelar extends StatefulWidget {
  const _HojaCancelar({required this.sesion, required this.reporte});

  final Sesion sesion;
  final Reporte reporte;

  @override
  State<_HojaCancelar> createState() => _EstadoHojaCancelar();
}

class _EstadoHojaCancelar extends State<_HojaCancelar> {
  final _forma = GlobalKey<FormState>();
  final _razon = TextEditingController();
  bool _ocupado = false;
  String? _error;

  @override
  void dispose() {
    _razon.dispose();
    super.dispose();
  }

  Future<void> _confirmar() async {
    if (!_forma.currentState!.validate()) return;
    setState(() {
      _ocupado = true;
      _error = null;
    });
    try {
      final razon = _razon.text.trim();
      await widget.sesion.repositorio.cancelarReporte(
        widget.reporte.id,
        razon: razon.isEmpty ? null : razon,
      );
      if (mounted) Navigator.of(context).pop(true);
    } on ErrorApi catch (e) {
      if (mounted) {
        setState(() {
          _ocupado = false;
          _error = e.mensaje;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colores;
    final texto = Theme.of(context).textTheme;
    // Sube con el teclado para que el campo no quede tapado.
    final teclado = MediaQuery.viewInsetsOf(context).bottom;

    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + teclado),
        child: Form(
          key: _forma,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Semantics(
                header: true,
                child: Text(
                  '¿Cancelar este reporte?',
                  style: texto.headlineMedium,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Ya no se va a atender y no se puede deshacer. Seguirá en tu '
                'historial como cancelado.',
                style: texto.bodyMedium!.copyWith(color: c.tinta2),
              ),
              const SizedBox(height: 20),
              CampoWaypoint(
                etiqueta: 'Razón (opcional)',
                controlador: _razon,
                pista: 'Por ejemplo: ya lo repararon',
                mayusculas: TextCapitalization.sentences,
                lineas: 3,
                habilitado: !_ocupado,
                validador: validarRazonCancelacion,
              ),
              if (_error case final mensaje?) ...[
                const SizedBox(height: 12),
                Text(mensaje, style: texto.bodySmall!.copyWith(color: c.aviso)),
              ],
              const SizedBox(height: 20),
              FilledButton(
                onPressed: _ocupado ? null : _confirmar,
                style: FilledButton.styleFrom(
                  backgroundColor: c.aviso,
                  foregroundColor: c.placa,
                ),
                child: _ocupado
                    ? Semantics(
                        label: 'Cancelando',
                        child: const SizedBox.square(
                          dimension: 24,
                          child: CircularProgressIndicator(strokeWidth: 3),
                        ),
                      )
                    : const Text('Cancelar reporte'),
              ),
              const SizedBox(height: 12),
              OutlinedButton(
                onPressed: _ocupado
                    ? null
                    : () => Navigator.of(context).pop(false),
                child: const Text('Mantener reporte'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
