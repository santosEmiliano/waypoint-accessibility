import 'package:flutter/material.dart';

import '../modelos/usuario.dart';
import '../servicios/preferencias.dart';
import '../servicios/sesion.dart';
import '../tema/colores_waypoint.dart';
import '../tema/tema_waypoint.dart';
import '../utilidades/fechas.dart';
import 'acceso.dart';

/// Los datos de la cuenta, las preferencias de la app y cerrar sesión.
class PantallaPerfil extends StatelessWidget {
  const PantallaPerfil({super.key, required this.sesion});

  final Sesion sesion;

  // Pregunta antes de cerrar la sesión, porque se borra lo guardado.
  Future<void> _cerrarSesion(BuildContext context) async {
    final confirmado = await showDialog<bool>(
      context: context,
      builder: (contexto) => AlertDialog(
        title: const Text('¿Cerrar sesión?'),
        content: const Text(
          'Se borra del teléfono lo que se guardó de tu cuenta. Para volver a '
          'entrar necesitas tu correo y tu contraseña.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(contexto).pop(false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(contexto).pop(true),
            child: const Text('Cerrar sesión'),
          ),
        ],
      ),
    );
    if (confirmado != true || !context.mounted) return;

    final navegador = Navigator.of(context, rootNavigator: true);
    await sesion.cerrar();
    navegador.pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => PantallaAcceso(sesion: sesion)),
      (_) => false,
    );
  }

  @override
  Widget build(BuildContext context) {
    final texto = Theme.of(context).textTheme;
    final usuario = sesion.usuario;
    final preferencias = sesion.preferencias;

    return Scaffold(
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, medidas) {
            // En pantallas anchas el contenido no pasa de 560 y queda centrado.
            final lado = ((medidas.maxWidth - 560) / 2).clamp(
              20.0,
              double.infinity,
            );
            return ListView(
              padding: EdgeInsets.fromLTRB(lado, 16, lado, 24),
              children: [
                Semantics(
                  header: true,
                  child: Text('Perfil', style: texto.headlineLarge),
                ),
                const SizedBox(height: 16),
                if (usuario != null) _TarjetaCuenta(usuario: usuario),
                const SizedBox(height: 28),
                const _Titulo('Apariencia'),
                const SizedBox(height: 12),
                ValueListenableBuilder<ThemeMode>(
                  valueListenable: preferencias.tema,
                  builder: (context, tema, _) => _Opciones<ThemeMode>(
                    etiqueta: 'Tema',
                    valor: tema,
                    alCambiar: preferencias.cambiarTema,
                    opciones: const [
                      (ThemeMode.system, 'Sistema', Icons.phone_iphone),
                      (ThemeMode.light, 'Claro', Icons.light_mode_outlined),
                      (ThemeMode.dark, 'Oscuro', Icons.dark_mode_outlined),
                    ],
                  ),
                ),
                const SizedBox(height: 20),
                ValueListenableBuilder<TamanoTexto>(
                  valueListenable: preferencias.tamanoTexto,
                  builder: (context, tamano, _) => _Opciones<TamanoTexto>(
                    etiqueta: 'Tamaño del texto',
                    valor: tamano,
                    alCambiar: preferencias.cambiarTamanoTexto,
                    opciones: [
                      for (final t in TamanoTexto.values) (t, t.nombre, null),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'Se suma al tamaño que tengas en los ajustes del teléfono.',
                  style: texto.bodySmall,
                ),
                const SizedBox(height: 28),
                const _Titulo('Sesión'),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: () => _cerrarSesion(context),
                  icon: const Icon(Icons.logout),
                  label: const Text('Cerrar sesión'),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _Titulo extends StatelessWidget {
  const _Titulo(this.texto);

  final String texto;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      header: true,
      child: Text(texto, style: Theme.of(context).textTheme.titleMedium),
    );
  }
}

/// Nombre, correo, rol y desde cuándo tiene cuenta.
class _TarjetaCuenta extends StatelessWidget {
  const _TarjetaCuenta({required this.usuario});

  final Usuario usuario;

  // Las iniciales del nombre y el primer apellido, como "AL".
  String get _iniciales => usuario.nombre
      .trim()
      .split(RegExp(r'\s+'))
      .take(2)
      .map((parte) => parte.characters.first.toUpperCase())
      .join();

  @override
  Widget build(BuildContext context) {
    final c = context.colores;
    final texto = Theme.of(context).textTheme;
    final rol = usuario.esOperador ? 'Operador' : 'Usuario';
    final queHace = usuario.esOperador
        ? 'Atiendes los reportes de la bandeja.'
        : 'Reportas barreras y sigues su recorrido.';

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: c.placa,
        borderRadius: BorderRadius.circular(TemaWaypoint.radioBoton),
        border: Border.all(color: c.linea),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              ExcludeSemantics(
                child: Container(
                  width: 56,
                  height: 56,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: c.guia,
                    shape: BoxShape.circle,
                  ),
                  child: Text(
                    _iniciales,
                    // Las iniciales no crecen con el texto, para que quepan.
                    textScaler: TextScaler.noScaling,
                    style: texto.titleLarge!.copyWith(color: c.sobreGuia),
                  ),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(usuario.nombre, style: texto.titleLarge),
                    const SizedBox(height: 2),
                    Text(
                      usuario.correo,
                      style: texto.bodyMedium!.copyWith(color: c.tinta2),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Divider(color: c.linea),
          const SizedBox(height: 12),
          Text('$rol · $queHace', style: texto.bodyMedium),
          const SizedBox(height: 4),
          Text(
            'Con cuenta desde el ${fechaCorta(usuario.creacion)}',
            style: texto.bodySmall,
          ),
        ],
      ),
    );
  }
}

/// Una fila de botones para elegir una opción, como el tema.
class _Opciones<T> extends StatelessWidget {
  const _Opciones({
    required this.etiqueta,
    required this.valor,
    required this.opciones,
    required this.alCambiar,
  });

  final String etiqueta;
  final T valor;
  final List<(T, String, IconData?)> opciones;
  final ValueChanged<T> alCambiar;

  @override
  Widget build(BuildContext context) {
    final c = context.colores;
    final texto = Theme.of(context).textTheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(etiqueta, style: texto.labelMedium),
        const SizedBox(height: 8),
        SegmentedButton<T>(
          segments: [
            for (final (opcion, nombre, icono) in opciones)
              ButtonSegment(
                value: opcion,
                label: Text(nombre, textAlign: TextAlign.center),
                icon: icono == null ? null : Icon(icono, size: 20),
              ),
          ],
          selected: {valor},
          onSelectionChanged: (elegidas) => alCambiar(elegidas.single),
          showSelectedIcon: false,
          style: SegmentedButton.styleFrom(
            minimumSize: const Size(0, TemaWaypoint.altoMinimoTactil + 4),
            backgroundColor: c.placa,
            foregroundColor: c.tinta,
            selectedBackgroundColor: c.tinta,
            selectedForegroundColor: c.suelo,
            side: BorderSide(color: c.linea2, width: 1.5),
            textStyle: texto.labelMedium,
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
          ),
        ),
      ],
    );
  }
}
