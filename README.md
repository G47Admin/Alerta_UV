# UV Alert App

Aplicación Flutter que consulta el índice UV en tiempo real desde los servicios JSON de la Dirección Meteorológica de Chile (MeteoChile) y mantiene una notificación de fondo con el valor más reciente.

## Configuración de credenciales

MeteoChile exige un usuario registrado y un token personal para consumir el servicio `getRecienteUvb`.

1. Ingresa a [Servicios Climáticos](https://climatologia.meteochile.gob.cl/) y solicita acceso a los **Web Services** (requerimiento RE8011).
2. Una vez generado tu token, configura las credenciales en tiempo de ejecución con `--dart-define` (son necesarias para `flutter run`, `flutter build`, etc.).

```bash
flutter run \
	--dart-define=METEO_CHILE_USER=tu_correo@dominio.cl \
	--dart-define=METEO_CHILE_TOKEN=tu_token_generado
```

También puedes sobreescribir las credenciales cuando creas manualmente la instancia de `MeteoService` (por ejemplo en pruebas o scripts CLI).

## Verificación rápida de la conexión

Se agregó un pequeño script para comprobar la conectividad con el servicio antes de ejecutar la app:

```bash
dart run tool/check_services.dart \
	--station=410005 \
	--user=tu_correo@dominio.cl \
	--token=tu_token_generado
```

El comando imprime el último índice UV disponible para la estación solicitada (410005 corresponde a Puerto Montt). Si usas `--dart-define` al ejecutar Flutter no es necesario repetir `--user/--token` aquí.

## Ejecución de la app

1. Instala dependencias: `flutter pub get`.
2. Exporta/define las credenciales según la sección anterior.
3. Ejecuta `flutter run` para iniciar la interfaz y el servicio en segundo plano.

La pantalla principal muestra el último valor recibido y cambia de estado si ocurre un error de conexión (por ejemplo, credenciales inválidas o falta de datos en MeteoChile).
