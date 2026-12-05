// Flutter 3.47+ mueve Material a package:material_ui, que exige intl ^0.20; la guía RDA3
// fija intl ^0.19.0, así que se mantiene la librería Material del SDK (sigue funcionando).
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../config/api_config.dart';

import '../models/reserva_item.dart';
import '../models/servicio_item.dart';

/// Ancho máximo del contenido: la app se ve bien en teléfono, tablet y web.
const double anchoMaximo = 760;

String formatoMoneda(double? valor, [String moneda = 'USD']) {
  if (valor == null) return 'Precio no disponible';
  final simbolo = moneda == 'USD' ? 'US\$' : '$moneda ';
  return '$simbolo${NumberFormat('#,##0.00', 'en_US').format(valor)}';
}

String formatoFecha(DateTime? f) => f == null ? '—' : DateFormat("EEE d 'de' MMM yyyy", 'es').format(f);

String formatoFechaHora(DateTime? f) => f == null ? '—' : DateFormat("d MMM yyyy, HH:mm", 'es').format(f);

String formatoHora(DateTime? f) => f == null ? '—' : DateFormat('HH:mm', 'es').format(f);

/// Centra y limita el ancho del contenido en pantallas grandes.
class ContenidoCentrado extends StatelessWidget {
  final Widget child;
  const ContenidoCentrado({super.key, required this.child});

  @override
  Widget build(BuildContext context) => Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: anchoMaximo), child: child),
      );
}

/// Estado vacío o de error, siempre con "Reintentar" (nunca datos falsos).
class EstadoVacio extends StatelessWidget {
  final String? error;
  final String mensajeVacio;
  final Future<void> Function() onReintentar;

  const EstadoVacio({super.key, required this.error, required this.mensajeVacio, required this.onReintentar});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(32),
      child: Column(children: [
        Icon(error != null ? Icons.cloud_off : Icons.inventory_2_outlined, size: 48),
        const SizedBox(height: 12),
        Text(error ?? mensajeVacio, textAlign: TextAlign.center),
        const SizedBox(height: 12),
        FilledButton.icon(onPressed: onReintentar, icon: const Icon(Icons.refresh), label: const Text('Reintentar')),
      ]),
    );
  }
}

/// Imagen de red con indicador de carga e icono de "imagen no disponible"
/// cuando no hay foto o la descarga falla (nunca se usa una foto de relleno).
class FotoVehiculo extends StatelessWidget {
  final String? url;
  final double? width;
  final double? height;
  const FotoVehiculo({super.key, required this.url, this.width, this.height});

  Widget _marco(BuildContext context, Widget hijo) => Container(
        width: width,
        height: height,
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        alignment: Alignment.center,
        child: hijo,
      );

  Widget _noDisponible(BuildContext context) => _marco(
        context,
        Semantics(
          label: 'Imagen no disponible',
          child: Icon(Icons.image_not_supported_outlined, size: 36, color: Theme.of(context).colorScheme.outline),
        ),
      );

  @override
  Widget build(BuildContext context) {
    if (url == null) return _noDisponible(context);
    final dpr = MediaQuery.devicePixelRatioOf(context);
    return Image.network(
      url!,
      width: width,
      height: height,
      fit: BoxFit.cover,
      // Wikimedia responde 429 al agente genérico de Dart: se identifica la app.
      headers: const {'User-Agent': ApiConfig.userAgentImagenes},
      // Decodifica al tamaño mostrado (las fotos vienen a 1280 px).
      cacheWidth: width != null ? (width! * dpr).round() : null,
      loadingBuilder: (context, child, progreso) {
        if (progreso == null) return child;
        final total = progreso.expectedTotalBytes;
        return _marco(
          context,
          SizedBox(
            width: 24,
            height: 24,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              value: total != null && total > 0 ? progreso.cumulativeBytesLoaded / total : null,
            ),
          ),
        );
      },
      errorBuilder: (context, _, __) => _noDisponible(context),
    );
  }
}

/// Badge "Disponible" / "En inspección técnica — disponible a las HH:mm".
class BadgeDisponibilidad extends StatelessWidget {
  final VehiculoItem vehiculo;
  const BadgeDisponibilidad({super.key, required this.vehiculo});

  @override
  Widget build(BuildContext context) {
    final esquema = Theme.of(context).colorScheme;
    late final String texto;
    late final Color fondo;
    late final Color frente;
    late final IconData icono;
    if (vehiculo.enInspeccion) {
      final fin = vehiculo.finCooldown;
      texto = fin != null
          ? 'En inspección técnica — disponible a las ${formatoHora(fin)}'
          : 'En inspección técnica';
      fondo = Colors.amber.shade100;
      frente = Colors.brown.shade900;
      icono = Icons.cleaning_services;
    } else if (vehiculo.enMantenimiento) {
      texto = 'En mantenimiento';
      fondo = esquema.errorContainer;
      frente = esquema.onErrorContainer;
      icono = Icons.build;
    } else {
      texto = 'Disponible';
      fondo = Colors.green.shade100;
      frente = Colors.green.shade900;
      icono = Icons.check_circle;
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(color: fondo, borderRadius: BorderRadius.circular(12)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(icono, size: 14, color: frente),
        const SizedBox(width: 4),
        Flexible(child: Text(texto, style: TextStyle(color: frente, fontSize: 12, fontWeight: FontWeight.w600))),
      ]),
    );
  }
}

/// Chip de color por estado de reserva.
class ChipEstadoReserva extends StatelessWidget {
  final ReservaItem reserva;
  const ChipEstadoReserva({super.key, required this.reserva});

  @override
  Widget build(BuildContext context) {
    final (Color fondo, Color frente) = switch (reserva.estado) {
      EstadoReserva.confirmada => (Colors.green.shade100, Colors.green.shade900),
      EstadoReserva.asistida => (Colors.blue.shade100, Colors.blue.shade900),
      EstadoReserva.finalizada => (Colors.grey.shade300, Colors.grey.shade900),
      EstadoReserva.cancelada => (Colors.red.shade100, Colors.red.shade900),
      EstadoReserva.desconocido => (Colors.orange.shade100, Colors.orange.shade900),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(color: fondo, borderRadius: BorderRadius.circular(12)),
      child: Text(reserva.etiquetaEstado, style: TextStyle(color: frente, fontSize: 12, fontWeight: FontWeight.w700)),
    );
  }
}
