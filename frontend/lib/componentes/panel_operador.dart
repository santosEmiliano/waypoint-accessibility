import 'package:flutter/material.dart';

import '../modelos/estado.dart';
import '../modelos/evidencia.dart';
import '../modelos/movimiento.dart';
import '../modelos/reporte.dart';
import '../servicios/dispositivo.dart';
import '../servicios/error_api.dart';
import '../servicios/sesion.dart';
import '../tema/colores_waypoint.dart';
import '../utilidades/validadores.dart';
import 'campo_waypoint.dart';

/// Lo que el operador puede hacer con un reporte desde su detalle. Puede tomarlo,
/// pasarlo a la siguiente parada, agregar notas al recorrido, subir la foto de
/// la atención y marcarlo como resuelto.
///
/// Sigue las reglas de la API, solo el operador asignado lo mueve de una
/// parada a la siguiente, y no se resuelve sin la foto de la atención.
class PanelOperador extends StatefulWidget {
  const PanelOperador({
    super.key,
    required this.sesion,
    required this.dispositivo,
    required this.reporte,
    required this.evidencias,
    required this.historial,
    required this.estados,
    required this.alCambiar,
  });

  final Sesion sesion;
  final Dispositivo dispositivo;
  final Reporte reporte;
  final List<Evidencia> evidencias;
  final List<Movimiento> historial;
  final List<Estado> estados;

  /// Se llama después de cada cambio, con el aviso para mostrar. El detalle
  /// vuelve a pedir el reporte.
  final ValueChanged<String> alCambiar;

  /// Si hay algo que hacer con el reporte. Los cancelados y los resueltos ya
  /// no admiten cambios.
  static bool aplica(Reporte reporte, List<Estado> estados) {
    final ultimo = estados.fold<int>(0, (m, e) => e.orden > m ? e.orden : m);
    return !reporte.cancelado && reporte.estado.orden < ultimo;
  }

  @override
  State<PanelOperador> createState() => _EstadoPanelOperador();
}

class _EstadoPanelOperador extends State<PanelOperador> {
  final _formaNota = GlobalKey<FormState>();
  final _nota = TextEditingController();
  bool _ocupado = false;
  String? _error;

  Reporte get _r => widget.reporte;

  Estado? get _siguiente =>
      widget.estados.where((e) => e.orden == _r.estado.orden + 1).firstOrNull;

  bool get _esUltimoPaso {
    final ultimo = widget.estados.fold<int>(
      0,
      (m, e) => e.orden > m ? e.orden : m,
    );
    return _r.estado.orden + 1 == ultimo;
  }

  bool get _hayFotoAtencion => widget.evidencias.any((e) => e.esDeAtencion);

  Movimiento? get _ultimaAccion =>
      widget.historial.where((m) => m.tipo == 'accion_correctiva').lastOrNull;

  String get _nombreDe => _r.usuario.nombre.split(' ').first;

  @override
  void dispose() {
    _nota.dispose();
    super.dispose();
  }

  // Corre una petición a la API con el panel bloqueado. Si la pantalla estaba
  // desactualizada (otro operador llegó primero o ya se movió), se recarga.
  Future<void> _hacer(Future<String?> Function() accion) async {
    setState(() {
      _ocupado = true;
      _error = null;
    });
    try {
      final aviso = await accion();
      if (!mounted) return;
      setState(() => _ocupado = false);
      if (aviso != null) widget.alCambiar(aviso);
    } on ErrorApi catch (e) {
      if (!mounted) return;
      setState(() => _ocupado = false);
      if (e.codigo == 'REPORTE_YA_ASIGNADO' ||
          e.codigo == 'ESTADO_DESACTUALIZADO') {
        widget.alCambiar(e.mensaje);
      } else {
        setState(() => _error = e.mensaje);
      }
    }
  }

  Future<void> _tomar() => _hacer(() async {
    await widget.sesion.repositorio.asignarReporte(_r.id);
    return 'Tomaste el reporte';
  });

  Future<void> _avanzar() async {
    final destino = _siguiente;
    if (destino == null) return;
    if (_esUltimoPaso && !await _confirmarResolver()) return;
    await _hacer(() async {
      await widget.sesion.repositorio.cambiarEstado(_r.id, destino.id);
      return 'El reporte pasó a ${destino.nombre}';
    });
  }

  Future<bool> _confirmarResolver() async {
    final si = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('¿Marcar como resuelto?'),
        content: Text(
          'Ya no se podrá mover ni agregar notas. $_nombreDe verá la foto de '
          'la atención en su reporte.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Seguir revisando'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Marcar como resuelto'),
          ),
        ],
      ),
    );
    return si ?? false;
  }

  Future<void> _subirFoto() => _hacer(() async {
    final dispositivo = widget.dispositivo;
    final foto = dispositivo.tieneCamara
        ? await dispositivo.tomarFoto()
        : (await dispositivo.elegirFotos(limite: 1)).firstOrNull;
    // Cerró la cámara sin tomar nada.
    if (foto == null) return null;
    await widget.sesion.repositorio.subirEvidencia(
      _r.id,
      foto.bytes,
      foto.nombre,
    );
    return 'Se subió la foto de la atención';
  });

  Future<void> _agregarNota() async {
    if (!_formaNota.currentState!.validate()) return;
    await _hacer(() async {
      await widget.sesion.repositorio.registrarAccion(_r.id, _nota.text.trim());
      _nota.clear();
      return 'Se agregó la nota al recorrido';
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colores;
    final texto = Theme.of(context).textTheme;
    final yo = widget.sesion.usuario?.id;
    final operador = _r.operador;

    final List<Widget> contenido;
    if (operador == null) {
      contenido = _porTomar(texto, c);
    } else if (operador.id != yo) {
      contenido = [
        _Titulo('Lo atiende ${operador.nombre}'),
        const SizedBox(height: 8),
        Text(
          'Solo quien lo tomó puede moverlo o agregar notas.',
          style: texto.bodyMedium!.copyWith(color: c.tinta2),
        ),
      ];
    } else {
      contenido = _asignado(texto, c);
    }

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: c.placa,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: c.linea, width: 2),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ...contenido,
          if (_error case final mensaje?) ...[
            const SizedBox(height: 14),
            Semantics(
              liveRegion: true,
              child: Text(
                mensaje,
                style: texto.bodyMedium!.copyWith(color: c.aviso),
              ),
            ),
          ],
        ],
      ),
    );
  }

  List<Widget> _porTomar(TextTheme texto, ColoresWaypoint c) => [
    const _Titulo('Nadie lo ha tomado'),
    const SizedBox(height: 8),
    Text(
      'Al tomarlo quedas como responsable y solo tú podrás moverlo.',
      style: texto.bodyMedium!.copyWith(color: c.tinta2),
    ),
    const SizedBox(height: 18),
    _Boton(
      texto: 'Tomar reporte',
      icono: Icons.pan_tool_outlined,
      ocupado: _ocupado,
      alTocar: _tomar,
    ),
  ];

  List<Widget> _asignado(TextTheme texto, ColoresWaypoint c) {
    final siguiente = _siguiente;
    final orden = _r.estado.orden;
    // Las notas solo se aceptan en análisis o en atención.
    final aceptaNotas = orden > 1;

    return [
      Text(
        'Asignado a ti',
        style: texto.labelMedium!.copyWith(color: c.tinta2),
      ),
      const SizedBox(height: 4),
      if (_esUltimoPaso) ...[
        const _Titulo('Para marcarlo como resuelto'),
        const SizedBox(height: 16),
        _Requisito(
          cumplido: _ultimaAccion != null,
          obligatorio: false,
          titulo: 'Acción correctiva',
          detalle:
              _ultimaAccion?.descripcion ??
              'Todavía no anotas qué se hizo. Puedes escribirlo abajo.',
        ),
        const SizedBox(height: 14),
        _Requisito(
          cumplido: _hayFotoAtencion,
          obligatorio: true,
          titulo: 'Foto de la obra terminada',
          detalle: _hayFotoAtencion
              ? 'Ya la subiste. $_nombreDe la verá en su reporte.'
              : 'Falta. Tómala en el lugar para que $_nombreDe vea el '
                    'resultado.',
        ),
        const SizedBox(height: 18),
        _Boton(
          texto: _hayFotoAtencion
              ? 'Agregar otra foto'
              : widget.dispositivo.tieneCamara
              ? 'Tomar foto de atención'
              : 'Subir foto de atención',
          icono: widget.dispositivo.tieneCamara
              ? Icons.photo_camera_outlined
              : Icons.upload,
          relleno: !_hayFotoAtencion,
          ocupado: _ocupado,
          alTocar: _subirFoto,
        ),
        const SizedBox(height: 12),
        _Boton(
          texto: 'Marcar como resuelto',
          icono: _hayFotoAtencion ? Icons.check : Icons.lock_outline,
          relleno: _hayFotoAtencion,
          ocupado: _ocupado,
          // Sin la foto, la API lo rechaza, así que el botón se bloquea antes.
          alTocar: _hayFotoAtencion ? _avanzar : null,
        ),
      ] else if (siguiente != null) ...[
        _Titulo('Siguiente parada: ${siguiente.nombre}'),
        const SizedBox(height: 8),
        Text(
          orden == 1
              ? 'Pásalo a ${siguiente.nombre} cuando empieces a revisarlo. '
                    'Desde ahí $_nombreDe ya no podrá editarlo.'
              : 'Pásalo a ${siguiente.nombre} cuando ya se esté arreglando.',
          style: texto.bodyMedium!.copyWith(color: c.tinta2),
        ),
        const SizedBox(height: 18),
        _Boton(
          texto: 'Pasar a ${siguiente.nombre}',
          icono: Icons.arrow_forward,
          ocupado: _ocupado,
          alTocar: _avanzar,
        ),
      ],
      if (aceptaNotas) ...[
        const SizedBox(height: 20),
        Divider(color: c.linea, height: 1, thickness: 1),
        const SizedBox(height: 18),
        Form(
          key: _formaNota,
          child: CampoWaypoint(
            etiqueta: 'Nota para el recorrido',
            controlador: _nota,
            pista: 'Qué hiciste o qué sigue. $_nombreDe la verá en su reporte.',
            mayusculas: TextCapitalization.sentences,
            lineas: 3,
            habilitado: !_ocupado,
            validador: validarNota,
          ),
        ),
        const SizedBox(height: 12),
        OutlinedButton(
          onPressed: _ocupado ? null : _agregarNota,
          child: const Text('Agregar nota'),
        ),
      ],
    ];
  }
}

class _Titulo extends StatelessWidget {
  const _Titulo(this.texto);

  final String texto;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      header: true,
      child: Text(texto, style: Theme.of(context).textTheme.titleLarge),
    );
  }
}

/// Un renglón de la lista para resolver. Palomita si ya está, signo de
/// admiración si falta y es obligatorio, círculo vacío si falta y es opcional.
class _Requisito extends StatelessWidget {
  const _Requisito({
    required this.cumplido,
    required this.obligatorio,
    required this.titulo,
    required this.detalle,
  });

  final bool cumplido;
  final bool obligatorio;
  final String titulo;
  final String detalle;

  @override
  Widget build(BuildContext context) {
    final c = context.colores;
    final texto = Theme.of(context).textTheme;
    final falta = !cumplido && obligatorio;

    final Widget icono;
    if (cumplido) {
      icono = Container(
        width: 28,
        height: 28,
        decoration: BoxDecoration(color: c.tinta, shape: BoxShape.circle),
        child: Icon(Icons.check, size: 18, color: c.suelo),
      );
    } else {
      icono = Container(
        width: 28,
        height: 28,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(color: falta ? c.aviso : c.linea2, width: 2),
        ),
        child: falta
            ? Icon(Icons.priority_high, size: 16, color: c.aviso)
            : null,
      );
    }

    final estado = cumplido ? 'listo' : (obligatorio ? 'falta' : 'opcional');
    return MergeSemantics(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ExcludeSemantics(child: icono),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  titulo,
                  style: texto.titleMedium,
                  semanticsLabel: '$titulo, $estado',
                ),
                const SizedBox(height: 4),
                Text(
                  detalle,
                  style: texto.bodyMedium!.copyWith(
                    color: falta ? c.aviso : c.tinta2,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Boton extends StatelessWidget {
  const _Boton({
    required this.texto,
    required this.icono,
    required this.ocupado,
    required this.alTocar,
    this.relleno = true,
  });

  final String texto;
  final IconData icono;
  final bool ocupado;
  final bool relleno;
  final VoidCallback? alTocar;

  @override
  Widget build(BuildContext context) {
    final alPresionar = ocupado ? null : alTocar;
    final icon = Icon(icono);
    final label = Text(texto, textAlign: TextAlign.center);
    return relleno
        ? FilledButton.icon(onPressed: alPresionar, icon: icon, label: label)
        : OutlinedButton.icon(onPressed: alPresionar, icon: icon, label: label);
  }
}
