/// Configuración de conectividad. La URL base se inyecta en compilación:
///   flutter build apk --release --dart-define=API_URL=https://.../api/v3
/// Así no se edita código al cambiar de entorno y no hay secretos en el APK.
class ApiConfig {
  ApiConfig._();

  /// Base del contrato oficial `autos-openapi-v3.yaml`.
  static const String baseUrl = String.fromEnvironment(
    'API_URL',
    defaultValue: 'https://rentafacil-autos-api.azurewebsites.net/api/v3',
  );

  /// El login de clientes (`POST /auth/token`) es una ruta propia que ya existe
  /// en el backend bajo `/api/v1` (la misma que usa el frontend web). Se deriva
  /// de [baseUrl] para no mantener una segunda URL.
  static String get authBaseUrl =>
      baseUrl.replaceFirst(RegExp(r'/api/v\d+/?$'), '/api/v1');

  /// Lecturas (catálogo, detalle, mis reservas, login).
  static const Duration timeoutLectura = Duration(seconds: 20);

  /// Mutaciones (crear y cancelar reserva).
  static const Duration timeoutReserva = Duration(seconds: 45);

  /// Sondeo silencioso del catálogo y de "Mis reservas".
  static const Duration intervaloSondeo = Duration(seconds: 12);

  /// Origen de la API (esquema + host), para resolver rutas de imagen relativas.
  static String get origen {
    final uri = Uri.parse(baseUrl);
    return uri.hasAuthority ? '${uri.scheme}://${uri.authority}' : '';
  }

  /// User-Agent descriptivo para descargar fotos. Wikimedia Commons (origen de
  /// la mayoría de las fotos) limita con HTTP 429 a clientes con el agente
  /// genérico `Dart/x (dart:io)` según su política de robots
  /// (https://w.wiki/4wJS); los navegadores no tienen ese problema.
  static const String userAgentImagenes =
      'RentaFacilMobile/1.0 (https://booking-rentafacil-reto1.vercel.app) Flutter';

  /// Ventana mínima de cancelación (regla del backend, que tiene la última palabra).
  static const int horasMinimasCancelacion = 24;
}
