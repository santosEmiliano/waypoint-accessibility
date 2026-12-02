import 'package:flutter/material.dart';

import '../componentes/estados_carga.dart';
import '../componentes/ruta_paradas.dart';
import '../modelos/estado.dart';
import '../modelos/reporte.dart';
import '../servicios/repositorio_waypoint.dart';
import '../servicios/sesion.dart';
import '../tema/colores_waypoint.dart';
import '../utilidades/fechas.dart';
import 'detalle.dart';

/// Pantalla de la bandeja del operador, los reportes que tiene asignados y los que nadie
/// ha tomado. Al tocar uno se abre su detalle con las acciones del operador.
class PantallaAdministracion extends StatefulWidget {
  const PantallaAdministracion({super.key, required this.sesion});

  final Sesion sesion;

  @override
  State<PantallaAdministracion> createState() =>
      _EstadoPantallaAdministracion();
}

class _Bandeja {
  const _Bandeja(this.estados, this.asignados, this.porTomar);

  final List<Estado> estados;
  final List<Reporte> asignados;
  final List<Reporte> porTomar;
}

class _EstadoPantallaAdministracion extends State<PantallaAdministracion> {
  late Future<_Bandeja> _carga = _cargar();

  @override
  void initState() {
    super.initState();
    widget.sesion.cambiosReportes.addListener(_recargar);
  }

  @override
  void dispose() {
    widget.sesion.cambiosReportes.removeListener(_recargar);
    super.dispose();
  }

  Future<_Bandeja> _cargar() async {
    final repositorio = widget.sesion.repositorio;
    final estados = [...await repositorio.listarEstados()]
      ..sort((a, b) => a.orden.compareTo(b.orden));

    // La API no filtra por operador, así que se piden los reportes de cada
    // parada que falta por resolver (todas menos la última) y se separan aquí.
    // Los resueltos no se piden porque ya no hay nada que hacer con ellos.
    final abiertos = estados.take(estados.length - 1);
    final porParada = await Future.wait([
      for (final e in abiertos)
        repositorio.listarReportes(
          idEstado: e.id,
          orden: OrdenReportes.actualizacion,
        ),
    ]);
    final reportes = porParada.expand((r) => r).toList()
      ..sort((a, b) => b.actualizacion.compareTo(a.actualizacion));

    final yo = widget.sesion.usuario?.id;
    return _Bandeja(
      estados,
      reportes.where((r) => r.operador?.id == yo).toList(),
      // Los más viejos primero, porque son los que llevan más tiempo esperando.
      reportes.where((r) => r.operador == null).toList()
        ..sort((a, b) => a.creacion.compareTo(b.creacion)),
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

  void _abrir(Reporte reporte) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) =>
            PantallaDetalle(sesion: widget.sesion, idReporte: reporte.id),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: FutureBuilder<_Bandeja>(
          future: _carga,
          builder: (context, estado) {
            if (estado.hasError) {
              return ErrorWaypoint(
                mensaje: ErrorWaypoint.mensajeDe(
                  estado.error,
                  porDefecto: 'No se pudo cargar la bandeja.',
                ),
                alReintentar: _recargar,
              );
            }
            final bandeja = estado.data;
            if (bandeja == null) {
              return const CargandoWaypoint(mensaje: 'Cargando la bandeja');
            }
            return RefreshIndicator(
              onRefresh: _recargar,
              child: _contenido(context, bandeja),
            );
          },
        ),
      ),
    );
  }

  Widget _contenido(BuildContext context, _Bandeja bandeja) {
    final c = context.colores;
    final texto = Theme.of(context).textTheme;
    final asignados = bandeja.asignados.length;
    final porTomar = bandeja.porTomar.length;

    final bajada = switch ((asignados, porTomar)) {
      (0, 0) =>
        'No hay reportes pendientes. Cuando alguien reporte una '
            'barrera, aparecerá aquí.',
      (0, _) => 'No tienes reportes asignados. Toma uno de la lista.',
      _ => 'Toca un reporte para moverlo a la siguiente parada.',
    };

    return LayoutBuilder(
      builder: (context, medidas) {
        final lado = ((medidas.maxWidth - 560) / 2).clamp(
          20.0,
          double.infinity,
        );
        return ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.fromLTRB(lado, 16, lado, 24),
          children: [
            Semantics(
              header: true,
              child: Text('Bandeja', style: texto.headlineLarge),
            ),
            const SizedBox(height: 6),
            Text(bajada, style: texto.bodyMedium!.copyWith(color: c.tinta2)),
            const SizedBox(height: 24),
            _Grupo(
              titulo: 'Asignados a ti',
              reportes: bandeja.asignados,
              vacio: 'Todavía no tomas ningún reporte.',
              estados: bandeja.estados,
              alTocar: _abrir,
            ),
            const SizedBox(height: 28),
            _Grupo(
              titulo: 'Por tomar',
              reportes: bandeja.porTomar,
              vacio: 'No hay reportes esperando.',
              estados: bandeja.estados,
              alTocar: _abrir,
            ),
          ],
        );
      },
    );
  }
}

class _Grupo extends StatelessWidget {
  const _Grupo({
    required this.titulo,
    required this.reportes,
    required this.vacio,
    required this.estados,
    required this.alTocar,
  });

  final String titulo;
  final List<Reporte> reportes;
  final String vacio;
  final List<Estado> estados;
  final ValueChanged<Reporte> alTocar;

  @override
  Widget build(BuildContext context) {
    final c = context.colores;
    final texto = Theme.of(context).textTheme;
    final estilo = texto.titleMedium!.copyWith(color: c.tinta2);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          header: true,
          label: '$titulo, ${reportes.length}',
          excludeSemantics: true,
          child: Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(
              children: [
                Expanded(child: Text(titulo, style: estilo)),
                Text('${reportes.length}', style: estilo),
              ],
            ),
          ),
        ),
        if (reportes.isEmpty)
          Container(
            padding: const EdgeInsets.symmetric(vertical: 14),
            decoration: BoxDecoration(
              border: Border(top: BorderSide(color: c.linea)),
            ),
            child: Text(
              vacio,
              style: texto.bodyMedium!.copyWith(color: c.tinta2),
            ),
          )
        else
          for (final r in reportes)
            _FilaBandeja(
              reporte: r,
              total: estados.length,
              alTocar: () => alTocar(r),
            ),
      ],
    );
  }
}

class _FilaBandeja extends StatelessWidget {
  const _FilaBandeja({
    required this.reporte,
    required this.total,
    required this.alTocar,
  });

  final Reporte reporte;
  final int total;
  final VoidCallback alTocar;

  // "Reportado el 18 nov" o "En atención desde el 14 nov".
  String get _cuando {
    final estado = reporte.estado;
    if (estado.orden == 1) {
      return '${estado.nombre} el ${fechaCorta(reporte.creacion)}';
    }
    return '${estado.nombre} desde el ${fechaCorta(reporte.actualizacion)}';
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colores;
    final texto = Theme.of(context).textTheme;

    return MergeSemantics(
      child: Semantics(
        button: true,
        child: InkWell(
          onTap: alTocar,
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 14),
            decoration: BoxDecoration(
              border: Border(top: BorderSide(color: c.linea)),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(reporte.titulo, style: texto.titleMedium),
                      const SizedBox(height: 4),
                      Text(
                        reporte.ubicacion,
                        style: texto.bodyMedium!.copyWith(color: c.tinta2),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 10,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          RutaParadas(
                            parada: reporte.estado.orden,
                            total: total,
                          ),
                          Text(_cuando, style: texto.bodySmall),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                Icon(Icons.chevron_right, color: c.tinta2, size: 24),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
