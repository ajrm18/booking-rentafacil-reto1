import '../config/api_config.dart';
import 'json_utils.dart';

/// Estado visible de una reserva en la app.
enum EstadoReserva { confirmada, asistida, finalizada, cancelada, desconocido }

/// Orden de renta (schema `AutoOrderResponseV2` del contrato v3).
class ReservaItem {
  final String orderId;

  /// Localizador PNR de 8 caracteres (también es el `external_order_id` del Booking).
  final String pnr;

  /// Estado tal como lo envía la API (CONFIRMED, CANCELLED, CONFIRMADO_ASISTIDO, COMPLETADA...).
  final String estadoApi;
  final String? vehicleId;
  final String? vehiculoNombre;
  final String? fotoUrl;
  final String? pickupDate;
  final String? dropoffDate;
  final DateTime? retiro;
  final DateTime? devolucion;
  final String? lugarRetiro;
  final double? total;
  final String moneda;
  final String? cobertura;
  final String? voucherQrData;
  final bool entregaCompletada;
  final String? refundId;
  final double? montoReembolsado;

  const ReservaItem({
    required this.orderId,
    required this.pnr,
    required this.estadoApi,
    this.vehicleId,
    this.vehiculoNombre,
    this.fotoUrl,
    this.pickupDate,
    this.dropoffDate,
    this.retiro,
    this.devolucion,
    this.lugarRetiro,
    this.total,
    this.moneda = 'USD',
    this.cobertura,
    this.voucherQrData,
    this.entregaCompletada = false,
    this.refundId,
    this.montoReembolsado,
  });

  factory ReservaItem.fromJson(Map<String, dynamic> json) {
    final pnr = firstString(json, const ['pnr', 'codigo_reserva', 'locator', 'external_order_id']) ?? '';
    final orderId = firstString(json, const ['order_id', 'id', 'reserva_id']) ?? pnr;

    final vehiculo = mapOf(json, 'vehiculo');
    final recogida = mapOf(json, 'recogida');
    final devolucionMap = mapOf(json, 'devolucion');
    final checkins = mapOf(json, 'checkins');
    final entrega = checkins != null ? mapOf(checkins, 'entrega') : null;
    final refund = mapOf(json, 'refund');

    final pickupDate = firstString(json, const ['pickup_date', 'fecha_recogida']);
    final dropoffDate = firstString(json, const ['dropoff_date', 'fecha_devolucion']);
    final pickupTime = firstString(json, const ['pickup_time', 'hora_recogida']);
    final dropoffTime = firstString(json, const ['dropoff_time', 'hora_devolucion']);

    // Fecha y hora real del retiro: `recogida.fecha_hora` (ISO UTC) o fecha + hora.
    final retiro = toDateTime(recogida?['fecha_hora']) ?? _combinar(pickupDate, pickupTime);
    final devolucion = toDateTime(devolucionMap?['fecha_hora']) ?? _combinar(dropoffDate, dropoffTime);

    String? nombreVehiculo;
    if (vehiculo != null) {
      final n = [firstString(vehiculo, const ['marca']), firstString(vehiculo, const ['modelo'])]
          .whereType<String>()
          .join(' ');
      if (n.isNotEmpty) nombreVehiculo = n;
    }

    return ReservaItem(
      orderId: orderId,
      pnr: pnr,
      estadoApi: (firstString(json, const ['status', 'estado']) ?? 'DESCONOCIDO').toUpperCase(),
      vehicleId: firstString(json, const ['vehicle_id', 'auto_id']),
      vehiculoNombre: nombreVehiculo,
      fotoUrl: vehiculo != null ? firstString(vehiculo, const ['foto_url']) : null,
      pickupDate: pickupDate,
      dropoffDate: dropoffDate,
      retiro: retiro,
      devolucion: devolucion,
      lugarRetiro: recogida != null ? firstString(recogida, const ['lugar']) : null,
      total: toDouble(json['total_price'] ?? json['precio_total_monto']),
      moneda: firstString(json, const ['moneda', 'currency']) ??
          firstString(mapOf(json, 'total_price') ?? const {}, const ['currency']) ??
          'USD',
      cobertura: firstString(json, const ['tipo_cobertura', 'coverage_type', 'cobertura']),
      voucherQrData: firstString(json, const ['voucher_qr_data', 'voucher_qr_payload']),
      entregaCompletada: (entrega != null && (toBool(entrega['completado']) ?? false)),
      refundId: (refund != null ? firstString(refund, const ['refund_id']) : null) ??
          firstString(json, const ['reembolso_id']),
      montoReembolsado: toDouble(refund?['amount'] ?? json['monto_reembolsado']),
    );
  }

  static DateTime? _combinar(String? fecha, String? hora) {
    if (fecha == null) return null;
    final h = (hora != null && RegExp(r'^\d{2}:\d{2}$').hasMatch(hora)) ? hora : '00:00';
    return DateTime.tryParse('${fecha}T$h:00');
  }

  /// Mapeo tolerante de los estados de la API a lo que ve el cliente.
  EstadoReserva get estado {
    switch (estadoApi) {
      case 'CANCELLED':
      case 'CANCELED':
      case 'CANCELADA':
      case 'CANCELADO':
        return EstadoReserva.cancelada;
      case 'CONFIRMADO_ASISTIDO':
      case 'ENTREGADO':
      case 'EN_USO':
      case 'IN_PROGRESS':
        return EstadoReserva.asistida;
      case 'COMPLETADA':
      case 'COMPLETED':
      case 'FINALIZADA':
      case 'FINALIZADO':
        return EstadoReserva.finalizada;
      case 'CONFIRMED':
      case 'CONFIRMADA':
      case 'CONFIRMADO':
        if (entregaCompletada) return EstadoReserva.asistida;
        // "Finalizada" es solo de presentación: confirmada cuya devolución ya pasó.
        if (devolucion != null && devolucion!.isBefore(DateTime.now())) return EstadoReserva.finalizada;
        return EstadoReserva.confirmada;
      default:
        return EstadoReserva.desconocido;
    }
  }

  String get etiquetaEstado {
    switch (estado) {
      case EstadoReserva.confirmada:
        return 'CONFIRMADA';
      case EstadoReserva.asistida:
        return 'EN USO (CONFIRMADO_ASISTIDO)';
      case EstadoReserva.finalizada:
        return 'FINALIZADA';
      case EstadoReserva.cancelada:
        return 'CANCELADA';
      case EstadoReserva.desconocido:
        return estadoApi; // estado desconocido: se muestra tal cual
    }
  }

  /// Regla de 24 h reflejada en la app (el backend tiene la última palabra).
  bool puedeCancelar([DateTime? ahora]) {
    if (estado != EstadoReserva.confirmada || retiro == null) return false;
    final diferencia = retiro!.difference(ahora ?? DateTime.now());
    return diferencia.inMinutes >= ApiConfig.horasMinimasCancelacion * 60;
  }

  /// Contenido del QR: el `voucher_qr_data` real del backend; si no viene, el PNR real.
  String get contenidoQr =>
      (voucherQrData != null && voucherQrData!.isNotEmpty) ? voucherQrData! : 'BOOKING-RESERVA:$pnr';

  /// Copia con el estado que confirmó el backend al cancelar.
  ReservaItem cancelada({String? refundId, double? monto}) => ReservaItem(
        orderId: orderId,
        pnr: pnr,
        estadoApi: 'CANCELLED',
        vehicleId: vehicleId,
        vehiculoNombre: vehiculoNombre,
        fotoUrl: fotoUrl,
        pickupDate: pickupDate,
        dropoffDate: dropoffDate,
        retiro: retiro,
        devolucion: devolucion,
        lugarRetiro: lugarRetiro,
        total: total,
        moneda: moneda,
        cobertura: cobertura,
        voucherQrData: voucherQrData,
        entregaCompletada: entregaCompletada,
        refundId: refundId ?? this.refundId,
        montoReembolsado: monto ?? montoReembolsado,
      );
}
