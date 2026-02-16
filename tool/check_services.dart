import 'dart:io';

import 'package:uv_alert_app/services/meteo_service.dart';

Future<void> main() async {
  final MeteoService service = MeteoService();

  try {
    final double uv = await service.getUVIndex();
    stdout.writeln(
      'Conexión exitosa con OpenWeather · UV ${uv.toStringAsFixed(2)}',
    );
  } catch (error, stackTrace) {
    stderr.writeln('Falló la verificación del servicio: $error');
    stderr.writeln(stackTrace);
    exitCode = 1;
  }
}
