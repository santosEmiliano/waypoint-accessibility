import 'dart:async';
import 'dart:typed_data';

import 'package:waypoint/servicios/dispositivo.dart';

/// La cámara, la galería y el GPS de mentira.
class DispositivoFalso extends Dispositivo {
  DispositivoFalso({this.errorUbicacion});

  final ErrorUbicacion? errorUbicacion;
  int fotosTomadas = 0;

  final _sacudidas = StreamController<void>.broadcast();

  /// Simula que se agitó el teléfono.
  void agitar() => _sacudidas.add(null);

  @override
  bool get tieneAcelerometro => true;

  @override
  Stream<void> get agitaciones => _sacudidas.stream;

  @override
  bool get tieneCamara => true;

  FotoElegida _foto() => FotoElegida(
    // Un PNG de 1 × 1 para que Image.memory tenga algo que dibujar.
    bytes: Uint8List.fromList(_png),
    nombre: 'foto-${++fotosTomadas}.jpg',
  );

  @override
  Future<FotoElegida?> tomarFoto() async => _foto();

  @override
  Future<List<FotoElegida>> elegirFotos({required int limite}) async => [
    for (var i = 0; i < 2 && i < limite; i++) _foto(),
  ];

  @override
  Future<Ubicacion> tomarUbicacion() async {
    if (errorUbicacion case final error?) throw error;
    return const Ubicacion(
      latitud: 21.91381234,
      longitud: -102.31,
      precision: 8,
    );
  }

  @override
  Future<void> abrirAjustes() async {}
}

const _png = [
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D, //
  0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
  0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4, 0x89, 0x00, 0x00, 0x00,
  0x0D, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x63, 0xF8, 0xCF, 0xC0, 0xF0,
  0x1F, 0x00, 0x05, 0x00, 0x01, 0xFF, 0x89, 0x99, 0x3D, 0x1D, 0x00, 0x00,
  0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82,
];
