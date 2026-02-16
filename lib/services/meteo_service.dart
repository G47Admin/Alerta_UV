import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

class MeteoService {
  MeteoService({String? apiKey, double? lat, double? lon, http.Client? client})
    : lat = lat ?? _defaultLat,
      lon = lon ?? _defaultLon,
      _apiKey = (apiKey ?? _envApiKey).trim(),
      _client = client ?? http.Client();

  static const double _defaultLat = -41.4346;
  static const double _defaultLon = -73.0970;
  static const String _envApiKey = String.fromEnvironment(
    'OPENWEATHER_KEY',
    defaultValue: 'a4df701007c242dbd0d006a4e3cc8c70',
  );

  final double lat;
  final double lon;
  final String _apiKey;
  final http.Client _client;

  Future<double> getUVIndex() async {
    _ensureApiKey();

    final Uri url = Uri.parse(
      'https://api.openweathermap.org/data/3.0/onecall?lat=$lat&lon=$lon&exclude=minutely,hourly,daily,alerts&appid=$_apiKey',
    );

    try {
      debugPrint('Consultando OpenWeather...');
      final http.Response response = await _client.get(url);

      if (response.statusCode == 200) {
        final dynamic data = jsonDecode(response.body);
        final double uvValue = (data['current']['uvi'] as num).toDouble();
        debugPrint('Dato recibido de OpenWeather: UV $uvValue');
        return uvValue;
      } else {
        debugPrint('Error OpenWeather: ${response.statusCode}');
        debugPrint('Mensaje: ${response.body}');
        return 0.0;
      }
    } catch (error) {
      debugPrint('Error de conexión: $error');
      return 0.0;
    }
  }

  void _ensureApiKey() {
    if (_apiKey.isEmpty) {
      throw StateError(
        'No se encontró la API key de OpenWeather. Define OPENWEATHER_KEY usando --dart-define o pásala al constructor.',
      );
    }
  }
}
