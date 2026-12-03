// Smoke test funcional contra la API de producción usando EXACTAMENTE el mismo
// código de red y de modelos que la app (lib/services, lib/models).
//
// CREA UNA RESERVA REAL Y LUEGO LA CANCELA (emite auto.order.confirmed y
// auto.order.cancelled al Booking, como cualquier reserva de la app).
//
// Uso (las credenciales NO están en el código):
//   dart run tool/smoke_produccion.dart <email_cliente> <password> [YYYY-MM-DD retiro] [YYYY-MM-DD devolución]
// API distinta: dart run -DAPI_URL=https://.../api/v3 tool/smoke_produccion.dart ...
import 'dart:io';

import 'package:mobile_flutter/config/api_config.dart';
import 'package:mobile_flutter/services/api_service.dart';

Future<void> main(List<String> args) async {
  if (args.length < 2) {
    stderr.writeln('Uso: dart run tool/smoke_produccion.dart <email> <password> [retiro] [devolucion]');
    exit(64);
  }
  final retiro = args.length > 2 ? args[2] : '2027-06-15';
  final devolucion = args.length > 3 ? args[3] : '2027-06-17';
  var fallos = 0;
  void ok(String paso, bool cond, [String extra = '']) {
    if (!cond) fallos++;
    stdout.writeln('${cond ? 'OK  ' : 'FAIL'} $paso${extra.isEmpty ? '' : ' -> $extra'}');
  }

  stdout.writeln('API: ${ApiConfig.baseUrl}  (login: ${ApiConfig.authBaseUrl}/auth/token)');

  // 1. Login
  final sesion = await ApiService.login(args[0], args[1]);
  ApiService.token = sesion.token;
  ok('Login cliente', sesion.rol == 'client', '${sesion.email} rol=${sesion.rol} expira=${sesion.expira.toIso8601String()}');

  // 2. Catálogo real
  final catalogo = await ApiService.getCatalogo();
  ok('Catálogo GET /autos', catalogo.isNotEmpty, '${catalogo.length} vehículos');
  final conPrecio = catalogo.where((v) => v.precioDiario != null && v.reservable).toList()
    ..sort((a, b) => a.precioDiario!.compareTo(b.precioDiario!));
  final barato = conPrecio.first;
  ok('Vehículo más barato', true, '${barato.id} ${barato.nombre} ${barato.precioDiario} ${barato.moneda}/día');

  // 3. Detalle
  final detalle = await ApiService.getVehiculo(barato.id);
  ok('Detalle GET /autos/{id}', detalle.id == barato.id, 'estado=${detalle.estado} precio=${detalle.precioDiario}');

  // 4. Crear reserva (una Idempotency-Key)
  final clave = ApiService.nuevaIdempotencyKey();
  final payload = {
    'vehicle_id': barato.id,
    'pickup_date': retiro,
    'pickup_time': '10:00',
    'dropoff_date': devolucion,
    'dropoff_time': '10:00',
    'tipo_cobertura': 'BASICA',
    'driver': {
      'full_name': sesion.nombreCompleto.isEmpty ? 'Cliente Demo' : sesion.nombreCompleto,
      'email': sesion.email,
      'phone': '0983563584',
      'license_number': '1710034065',
      'age': 30,
    },
  };
  final creada = await ApiService.crearReserva(payload, idempotencyKey: clave);
  final r = creada.reserva;
  ok('Reserva POST /autos/orders/create', r.pnr.isNotEmpty && r.estadoApi == 'CONFIRMED',
      'pnr=${r.pnr} order_id=${r.orderId} status=${r.estadoApi} total=${r.total} ${r.moneda}');
  stdout.writeln('     idempotency_key=$clave');
  stdout.writeln('     voucher_qr_data=${r.contenidoQr}');

  // 5. Reintento con la MISMA clave (simula doble toque / timeout): no duplica
  final repetida = await ApiService.crearReserva(payload, idempotencyKey: clave);
  ok('Reintento con la misma Idempotency-Key no duplica', repetida.reserva.pnr == r.pnr, 'pnr=${repetida.reserva.pnr}');

  // 6. Mis reservas
  final mias = await ApiService.getMisReservas();
  final enLista = mias.where((x) => x.pnr == r.pnr).toList();
  ok('Mis reservas GET /autos/orders', enLista.length == 1, '${mias.length} reservas; nueva visible=${enLista.isNotEmpty}');
  ok('Regla 24 h: se puede cancelar', enLista.isNotEmpty && enLista.first.puedeCancelar(), 'retiro=${enLista.firstOrNull?.retiro}');

  // 7. Cancelar
  final cancel = await ApiService.cancelarReserva(r.pnr,
      motivo: 'Smoke test RDA3 app Flutter', idempotencyKey: ApiService.nuevaIdempotencyKey());
  ok('Cancelación POST /autos/orders/{id}/cancel', cancel['status'] == 'CANCELLED',
      'status=${cancel['status']} refund=${cancel['refund']}');

  // 8. Estado final desde la API
  final finalR = await ApiService.getReserva(r.pnr);
  ok('Estado final GET /autos/orders/{id}', finalR.estadoApi == 'CANCELLED', finalR.estadoApi);

  stdout.writeln(fallos == 0 ? '\nSMOKE TEST: TODO OK' : '\nSMOKE TEST: $fallos FALLOS');
  exit(fallos == 0 ? 0 : 1);
}
