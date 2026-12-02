import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import 'package:image_picker/image_picker.dart';
import 'package:sensors_plus/sensors_plus.dart';

import 'detector_sacudida.dart';

/// Una foto que se eligió o se tomó, lista para subirse.
class FotoElegida {
  const FotoElegida({required this.bytes, required this.nombre});

  /// Bytes y no ruta, porque en web no hay rutas de archivo.
  final Uint8List bytes;
  final String nombre;
}

/// Dónde está la persona al hacer el reporte.
class Ubicacion {
  const Ubicacion({
    required this.latitud,
    required this.longitud,
    this.precision,
  });

  final double latitud;
  final double longitud;

  /// En metros. Solo se muestra y la base de datos no la guarda, así que una
  /// ubicación que ya estaba en el reporte no la trae.
  final double? precision;
}

/// Por qué no se pudo tomar la ubicación, con el mensaje para la persona.
class ErrorUbicacion implements Exception {
  const ErrorUbicacion(this.mensaje, {this.irAAjustes = false});

  final String mensaje;

  /// Si el permiso se negó para siempre, solo se puede dar desde Ajustes.
  final bool irAAjustes;
}

/// Lo que la app le pide al teléfono: la cámara, la galería, el GPS y el
/// acelerómetro.
///
/// Las pantallas lo reciben por constructor para que en las pruebas se pueda
/// cambiar por uno falso, igual que el repositorio.
class Dispositivo {
  Dispositivo({ImagePicker? selector}) : _selector = selector ?? ImagePicker();

  final ImagePicker _selector;

  // Las fotos se achican y se guardan en JPEG, que es lo único que acepta la
  // API, y así pesan bastante menos que su límite de 5 MB.
  static const _anchoMaximo = 1600.0;
  static const _calidad = 80;

  /// En escritorio no hay cámara que abrir, así que solo se eligen archivos.
  bool get tieneCamara => _selector.supportsImageSource(ImageSource.camera);

  /// La foto que se tomó, o null si se cerró la cámara sin tomar ninguna.
  Future<FotoElegida?> tomarFoto() async {
    final archivo = await _selector.pickImage(
      source: ImageSource.camera,
      maxWidth: _anchoMaximo,
      imageQuality: _calidad,
      requestFullMetadata: false,
    );
    if (archivo == null) return null;
    return FotoElegida(
      bytes: await archivo.readAsBytes(),
      nombre: archivo.name,
    );
  }

  /// Las fotos elegidas de la galería, hasta [limite]. Vacía si no eligió nada.
  Future<List<FotoElegida>> elegirFotos({required int limite}) async {
    final archivos = await _selector.pickMultiImage(
      maxWidth: _anchoMaximo,
      imageQuality: _calidad,
      limit: limite,
      // Sin los metadatos (lugar y fecha de la foto) iOS no pide el permiso
      // de toda la galería, la persona solo comparte las fotos que elige.
      requestFullMetadata: false,
    );
    // Hay plataformas que ignoran el límite.
    return [
      for (final archivo in archivos.take(limite))
        FotoElegida(bytes: await archivo.readAsBytes(), nombre: archivo.name),
    ];
  }

  /// Pide el permiso si hace falta y toma la ubicación actual.
  /// Lanza [ErrorUbicacion] con un mensaje para mostrar si no se puede.
  Future<Ubicacion> tomarUbicacion() async {
    if (!await Geolocator.isLocationServiceEnabled()) {
      throw const ErrorUbicacion(
        'La ubicación del teléfono está apagada. Actívala y vuelve a intentar.',
      );
    }

    var permiso = await Geolocator.checkPermission();
    if (permiso == LocationPermission.denied) {
      permiso = await Geolocator.requestPermission();
    }
    if (permiso == LocationPermission.deniedForever) {
      throw const ErrorUbicacion(
        'No diste permiso de ubicación. Puedes darlo en Ajustes.',
        irAAjustes: true,
      );
    }
    if (permiso == LocationPermission.denied) {
      throw const ErrorUbicacion('No diste permiso de ubicación.');
    }

    try {
      final posicion = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 20),
        ),
      );
      return Ubicacion(
        latitud: posicion.latitude,
        longitud: posicion.longitude,
        precision: posicion.accuracy,
      );
    } catch (_) {
      throw const ErrorUbicacion(
        'No se pudo tomar la ubicación. Intenta de nuevo al aire libre.',
      );
    }
  }

  Future<void> abrirAjustes() => Geolocator.openAppSettings();

  /// Solo los teléfonos tienen un acelerómetro que sirva para esto. En web y en
  /// escritorio la pantalla se actualiza con el botón Actualizar. Tampoco en
  /// las pruebas (`flutter test`), donde no existe el sensor.
  bool get tieneAcelerometro =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.iOS ||
          defaultTargetPlatform == TargetPlatform.android) &&
      !Platform.environment.containsKey('FLUTTER_TEST');

  /// Emite un evento cada vez que se agita el teléfono. Sin acelerómetro no
  /// emite nada.
  Stream<void> get agitaciones {
    if (!tieneAcelerometro) return const Stream<void>.empty();
    final detector = DetectorDeSacudida();
    return userAccelerometerEventStream(
          samplingPeriod: SensorInterval.gameInterval,
        )
        // Si el sensor falla, la app sigue funcionando sin agitar.
        .handleError((Object _) {})
        .where((e) => detector.registrar(e.x, e.y, e.z, DateTime.now()))
        .map((_) {});
  }
}
