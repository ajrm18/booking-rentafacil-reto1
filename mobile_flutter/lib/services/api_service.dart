import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:http/http.dart' as http;
import 'package:uuid/uuid.dart';

import '../config/api_config.dart';
import '../models/json_utils.dart';
import '../models/reserva_item.dart';
import '../models/servicio_item.dart';

/// Error de la API en formato Problem Details (RFC 7807).
class ApiException implements Exception {
  final int status;
  final String mensaje;
  final String? code;
  final String? title;
  final String? correlationId;

  /// Cuerpo completo del Problem Details (extensiones como `disponible_desde`).
  final Map<String, dynamic> problema;

  const ApiException(
    this.status,
    this.mensaje, {
    this.code,
    this.title,
    this.correlationId,
    this.problema = const {},
  });

  bool get noAutorizado => status == 401;

  @override
  String toString() => mensaje;
}

/// Sesión del cliente devuelta por `POST /api/v1/auth/token`.
class SesionCliente {
  final String token;
  final String email;
  final String? nombre;
  final String? apellido;
  final String rol;
  final DateTime expira;

  const SesionCliente({
    required this.token,
    required this.email,
    required this.rol,
    required this.expira,
    this.nombre,
    this.apellido,
  });

  String get nombreCompleto => [nombre, apellido].whereType<String>().join(' ').trim();
  bool get vigente => DateTime.now().isBefore(expira);
}

/// Resultado de crear una reserva: el modelo y el JSON crudo del backend.
class ReservaCreada {
  final ReservaItem reserva;
  final Map<String, dynamic> json;
  const ReservaCreada(this.reserva, this.json);
}

/// Cliente HTTP centralizado: cabeceras, timeouts y errores RFC 7807.
/// Solo consume rutas que ya existen en el backend desplegado en Azure:
/// el contrato v3 y el login propio `/api/v1/auth/token`.
class ApiService {
  ApiService._();

  static const _uuid = Uuid();

  /// Cliente HTTP reemplazable (útil para pruebas). Por defecto, el real.
  static http.Client cliente = http.Client();

  /// JWT del cliente autenticado. Nunca hay API keys ni secretos en la app.
  static String? token;

  static Map<String, String> _headers({String? idempotencyKey, bool auth = false}) => {
        'Content-Type': 'application/json',
        'Accept': 'application/json',
        'X-Correlation-Id': _uuid.v4(),
        if (idempotencyKey != null) 'Idempotency-Key': idempotencyKey,
        if (auth && token != null) 'Authorization': 'Bearer $token',
      };

  static Uri _v3(String ruta, [Map<String, String>? query]) =>
      Uri.parse('${ApiConfig.baseUrl}$ruta').replace(queryParameters: query);

  static dynamic _decodificar(http.Response res) {
    final body = utf8.decode(res.bodyBytes);
    if (res.statusCode >= 200 && res.statusCode < 300) {
      if (body.isEmpty) return null;
      try {
        return jsonDecode(body);
      } catch (_) {
        throw ApiException(res.statusCode, 'El servidor respondió de forma inesperada. Intenta de nuevo.');
      }
    }
    String mensaje = kDebugMode
        ? 'Error del servidor (HTTP ${res.statusCode}).'
        : 'El servidor no pudo procesar la solicitud. Intenta de nuevo más tarde.';
    Map<String, dynamic> problema = const {};
    try {
      final d = jsonDecode(body);
      if (d is Map) {
        problema = Map<String, dynamic>.from(d);
        final detalle = firstString(problema, const ['detail', 'message', 'title']);
        if (detalle != null) mensaje = detalle;
        // invalid_params: se agregan los motivos concretos al mensaje.
        final invalidos = problema['invalid_params'] ?? problema['invalidParams'];
        if (invalidos is List && invalidos.isNotEmpty) {
          final motivos = invalidos
              .whereType<Map>()
              .map((p) => [p['name'], p['reason']].whereType<Object>().join(': '))
              .where((s) => s.isNotEmpty)
              .join('\n');
          if (motivos.isNotEmpty) mensaje = '$mensaje\n$motivos';
        }
      }
    } catch (_) {}
    throw ApiException(
      res.statusCode,
      mensaje,
      code: firstString(problema, const ['code']),
      title: firstString(problema, const ['title']),
      correlationId: firstString(problema, const ['correlation_id']) ?? res.headers['x-correlation-id'],
      problema: problema,
    );
  }

  /// Traduce cualquier error a un texto para el usuario.
  static String mensajeDeError(Object e) {
    if (e is ApiException) return e.mensaje;
    if (e is TimeoutException) return 'El servidor tardó demasiado en responder. Revisa tu conexión y reintenta.';
    if (e is http.ClientException) return 'Sin conexión con el servidor. Revisa tu conexión a Internet y reintenta.';
    return kDebugMode ? 'Ocurrió un error inesperado: $e' : 'Ocurrió un error inesperado. Intenta de nuevo.';
  }

  // ---------------------------------------------------------------------------
  // Autenticación: POST /api/v1/auth/token (ruta propia existente, fuera del v3)
  // ---------------------------------------------------------------------------

  static Future<SesionCliente> login(String email, String password) async {
    final res = await cliente
        .post(
          Uri.parse('${ApiConfig.authBaseUrl}/auth/token'),
          headers: _headers(),
          body: jsonEncode({'email': email.trim(), 'password': password}),
        )
        .timeout(ApiConfig.timeoutLectura);
    final d = _decodificar(res);
    if (d is! Map) throw const ApiException(500, 'Respuesta de login inesperada.');
    final json = Map<String, dynamic>.from(d);
    final jwt = firstString(json, const ['access_token', 'token']);
    if (jwt == null) throw const ApiException(500, 'La API no devolvió un token.');
    final user = mapOf(json, 'user') ?? const <String, dynamic>{};
    final segundos = toInt(json['expires_in']) ?? 3600;
    return SesionCliente(
      token: jwt,
      email: firstString(user, const ['email']) ?? email.trim(),
      nombre: firstString(user, const ['first_name', 'nombre']),
      apellido: firstString(user, const ['last_name', 'apellido']),
      rol: (firstString(user, const ['role', 'rol']) ?? 'client').toLowerCase(),
      expira: DateTime.now().add(Duration(seconds: segundos)),
    );
  }

  // ---------------------------------------------------------------------------
  // Catálogo (públicas): GET /autos, GET /autos/{id}, GET /autos/{id}/coberturas
  // ---------------------------------------------------------------------------

  /// Catálogo. Lanza ApiException o TimeoutException: la PANTALLA decide qué mostrar.
  /// [category] y [transmission] son los query params opcionales del contrato v3
  /// (`ALL` o null = sin filtro, no se envían).
  static Future<List<VehiculoItem>> getCatalogo({String? category, String? transmission}) async {
    final query = <String, String>{
      if (category != null && category != 'ALL') 'category': category,
      if (transmission != null && transmission != 'ALL') 'transmission': transmission,
    };
    final res = await cliente
        .get(_v3('/autos', query.isEmpty ? null : query), headers: _headers())
        .timeout(ApiConfig.timeoutLectura);
    final items = <VehiculoItem>[];
    for (final json in extraerLista(_decodificar(res))) {
      try {
        final v = VehiculoItem.fromJson(json);
        if (v.id.isNotEmpty) items.add(v);
      } catch (_) {
        // Un ítem malformado no tumba todo el catálogo.
      }
    }
    return items;
  }

  static Future<VehiculoItem> getVehiculo(String id) async {
    final res = await cliente
        .get(_v3('/autos/${Uri.encodeComponent(id)}'), headers: _headers())
        .timeout(ApiConfig.timeoutLectura);
    final d = _decodificar(res);
    if (d is! Map) throw const ApiException(500, 'Respuesta de detalle inesperada.');
    return VehiculoItem.fromJson(Map<String, dynamic>.from(d));
  }

  /// Opciones de cobertura (BASICA / TOTAL) con su costo diario real.
  static Future<List<Map<String, dynamic>>> getCoberturas(String id) async {
    final res = await cliente
        .get(_v3('/autos/${Uri.encodeComponent(id)}/coberturas'), headers: _headers())
        .timeout(ApiConfig.timeoutLectura);
    final d = _decodificar(res);
    return d is Map ? extraerLista({'data': d['opciones']}) : const [];
  }

  // ---------------------------------------------------------------------------
  // Reservas (Bearer JWT del cliente)
  // ---------------------------------------------------------------------------

  /// Reserva atómica: un solo POST /autos/orders/create. [idempotencyKey] la
  /// genera la pantalla de confirmación UNA vez y la reutiliza en reintentos.
  static Future<ReservaCreada> crearReserva(Map<String, dynamic> payload, {required String idempotencyKey}) async {
    final res = await cliente
        .post(
          _v3('/autos/orders/create'),
          headers: _headers(idempotencyKey: idempotencyKey, auth: true),
          body: jsonEncode(payload),
        )
        .timeout(ApiConfig.timeoutReserva);
    final d = _decodificar(res);
    if (d is! Map) throw const ApiException(500, 'Respuesta de reserva inesperada.');
    final json = Map<String, dynamic>.from(d);
    return ReservaCreada(ReservaItem.fromJson(json), json);
  }

  /// Mis reservas: GET /autos/orders. Con un JWT de rol CLIENTE el backend
  /// devuelve solo las órdenes cuyo dueño es el `sub` del token.
  static Future<List<ReservaItem>> getMisReservas() async {
    final res = await cliente
        .get(_v3('/autos/orders'), headers: _headers(auth: true))
        .timeout(ApiConfig.timeoutLectura);
    final items = <ReservaItem>[];
    for (final json in extraerLista(_decodificar(res))) {
      try {
        final r = ReservaItem.fromJson(json);
        if (r.pnr.isNotEmpty || r.orderId.isNotEmpty) items.add(r);
      } catch (_) {}
    }
    return items;
  }

  static Future<ReservaItem> getReserva(String id) async {
    final res = await cliente
        .get(_v3('/autos/orders/${Uri.encodeComponent(id)}'), headers: _headers(auth: true))
        .timeout(ApiConfig.timeoutLectura);
    final d = _decodificar(res);
    if (d is! Map) throw const ApiException(500, 'Respuesta de reserva inesperada.');
    return ReservaItem.fromJson(Map<String, dynamic>.from(d));
  }

  /// POST /autos/orders/{orderId}/cancel. Devuelve el JSON del backend.
  static Future<Map<String, dynamic>> cancelarReserva(
    String reservaId, {
    required String motivo,
    required String idempotencyKey,
  }) async {
    final res = await cliente
        .post(
          _v3('/autos/orders/${Uri.encodeComponent(reservaId)}/cancel'),
          headers: _headers(idempotencyKey: idempotencyKey, auth: true),
          body: jsonEncode({'reason': motivo, 'solicitante': 'CLIENTE'}),
        )
        .timeout(ApiConfig.timeoutReserva);
    final d = _decodificar(res);
    return d is Map ? Map<String, dynamic>.from(d) : <String, dynamic>{};
  }

  /// Nueva Idempotency-Key (UUID v4).
  static String nuevaIdempotencyKey() => _uuid.v4();
}
