import 'package:flutter/material.dart';

import '../componentes/estados_carga.dart';
import '../componentes/recorrido_vertical.dart';
import '../modelos/estado.dart';
import '../modelos/evidencia.dart';
import '../modelos/movimiento.dart';
import '../modelos/reporte.dart';
import '../servicios/config_api.dart';
import '../servicios/sesion.dart';
import '../tema/colores_waypoint.dart';
import '../utilidades/fechas.dart';
import '../utilidades/iconos_categoria.dart';
import '../utilidades/recorrido.dart';

/// Página del detalle de un reporte, sus fotos, sus datos y el recorrido con el
/// historial de sus estados. Para el usuario también es el seguimiento de su reporte.
class PantallaDetalle extends StatefulWidget {
  const PantallaDetalle({
    super.key,
    required this.sesion,
    required this.idReporte,
  });

  final Sesion sesion;
  final int idReporte;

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
  });

  final _Datos datos;
  final int? idYo;
  final Future<void> Function() alRecargar;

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
                      child: _Hoja(datos: widget.datos, idYo: widget.idYo),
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
  const _Hoja({required this.datos, required this.idYo});

  final _Datos datos;
  final int? idYo;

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
        // TODO(#33): editar y cancelar mientras siga en Reportado.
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
/// Primero van las del reporte y después las de la atención.
class _Fotos extends StatefulWidget {
  const _Fotos({required this.evidencias});

  final List<Evidencia> evidencias;

  @override
  State<_Fotos> createState() => _EstadoFotos();
}

class _EstadoFotos extends State<_Fotos> {
  int _actual = 0;

  late final List<Evidencia> _ordenadas = [
    ...widget.evidencias.where((e) => !e.esDeAtencion),
    ...widget.evidencias.where((e) => e.esDeAtencion),
  ];

  @override
  Widget build(BuildContext context) {
    final c = context.colores;
    final texto = Theme.of(context).textTheme;
    final fotos = _ordenadas;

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
            return Semantics(
              image: true,
              label: '$tipo, ${i + 1} de ${fotos.length}',
              child: Image.network(
                ConfigApi.archivo(foto.ruta),
                fit: BoxFit.cover,
                excludeFromSemantics: true,
                loadingBuilder: (context, hijo, avance) => avance == null
                    ? hijo
                    : const _FotoVacia(mensaje: 'Cargando la foto'),
                errorBuilder: (context, error, pila) =>
                    const _FotoVacia(mensaje: 'No se pudo cargar la foto'),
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
