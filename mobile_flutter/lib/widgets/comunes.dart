// Flutter 3.47+ mueve Material a package:material_ui, que exige intl ^0.20; la guía RDA3
// fija intl ^0.19.0, así que se mantiene la librería Material del SDK (sigue funcionando).
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../config/api_config.dart';
import '../config/tema_app.dart';

import '../models/reserva_item.dart';
import '../models/servicio_item.dart';

/// Ancho máximo del contenido: la app se ve bien en teléfono, tablet y web.
const double anchoMaximo = 700;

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
/// Con [BoxFit.contain] el auto se ve completo y el espacio sobrante queda con
/// el fondo neutro del tema (surfaceContainerHighest), en claro y en oscuro.
class FotoVehiculo extends StatelessWidget {
  final String? url;
  final double? width;
  final double? height;
  final BoxFit fit;
  final Alignment alignment;
  const FotoVehiculo({
    super.key,
    required this.url,
    this.width,
    this.height,
    this.fit = BoxFit.cover,
    this.alignment = Alignment.center,
  });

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
    final anchoLogico = width ?? MediaQuery.sizeOf(context).width;
    return ColoredBox(
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
      child: Image.network(
      url!,
      width: width,
      height: height,
      fit: fit,
      alignment: alignment,
      // Wikimedia responde 429 al agente genérico de Dart: se identifica la app.
      headers: const {'User-Agent': ApiConfig.userAgentImagenes},
      // Decodifica al tamaño mostrado (las fotos vienen a 1280 px).
      cacheWidth: (anchoLogico * dpr).round(),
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
      ),
    );
  }
}

/// Fotos del vehículo en un PageView con indicador de puntos. Cada foto va
/// completa (BoxFit.contain) en un marco 16:10 con fondo neutro del tema.
class GaleriaFotos extends StatefulWidget {
  final List<String> urls;
  const GaleriaFotos({super.key, required this.urls});

  @override
  State<GaleriaFotos> createState() => _GaleriaFotosState();
}

class _GaleriaFotosState extends State<GaleriaFotos> {
  final _paginas = PageController();
  int _actual = 0;

  @override
  void dispose() {
    _paginas.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final urls = widget.urls;
    if (urls.length <= 1) {
      return AspectRatio(
        aspectRatio: 16 / 10,
        child: FotoVehiculo(url: urls.isEmpty ? null : urls.first, fit: BoxFit.contain),
      );
    }
    final esquema = Theme.of(context).colorScheme;
    return Column(mainAxisSize: MainAxisSize.min, children: [
      AspectRatio(
        aspectRatio: 16 / 10,
        child: PageView.builder(
          controller: _paginas,
          itemCount: urls.length,
          onPageChanged: (i) => setState(() => _actual = i),
          itemBuilder: (_, i) => Semantics(
            label: 'Foto ${i + 1} de ${urls.length}',
            child: FotoVehiculo(url: urls[i], fit: BoxFit.contain),
          ),
        ),
      ),
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          for (var i = 0; i < urls.length; i++)
            GestureDetector(
              onTap: () => _paginas.animateToPage(i, duration: const Duration(milliseconds: 250), curve: Curves.easeOut),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                margin: const EdgeInsets.symmetric(horizontal: 4),
                width: i == _actual ? 18 : 8,
                height: 8,
                decoration: BoxDecoration(
                  color: i == _actual ? esquema.primary : esquema.outlineVariant,
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
            ),
        ]),
      ),
    ]);
  }
}

/// "Mis Reservas" de la AppBar: con texto en pantallas anchas y solo icono
/// (con tooltip) en celulares, para que el título de la AppBar no se corte.
class BotonMisReservas extends StatelessWidget {
  const BotonMisReservas({super.key});

  @override
  Widget build(BuildContext context) {
    void abrir() => Navigator.pushNamed(context, '/mis-reservas');
    if (MediaQuery.sizeOf(context).width < 600) {
      return IconButton(tooltip: 'Mis Reservas', onPressed: abrir, icon: const Icon(Icons.receipt_long));
    }
    return TextButton.icon(onPressed: abrir, icon: const Icon(Icons.receipt_long), label: const Text('Mis Reservas'));
  }
}

/// Badge "Disponible" / "En inspección técnica — disponible a las HH:mm".
class BadgeDisponibilidad extends StatelessWidget {
  final VehiculoItem vehiculo;
  const BadgeDisponibilidad({super.key, required this.vehiculo});

  @override
  Widget build(BuildContext context) {
    final colores = ColoresEstado.de(context);
    final String texto;
    final ParColor par;
    final IconData icono;
    if (vehiculo.enInspeccion) {
      final fin = vehiculo.finCooldown;
      texto = fin != null
          ? 'En inspección técnica — disponible a las ${formatoHora(fin)}'
          : 'En inspección técnica';
      par = colores.aviso;
      icono = Icons.cleaning_services;
    } else if (vehiculo.enMantenimiento) {
      texto = 'En mantenimiento';
      par = colores.peligro;
      icono = Icons.build;
    } else {
      texto = 'Disponible';
      par = colores.exito;
      icono = Icons.check_circle;
    }
    final (fondo, frente) = (par.fondo, par.frente);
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
    final colores = ColoresEstado.de(context);
    final (:fondo, :frente) = switch (reserva.estado) {
      EstadoReserva.confirmada => colores.exito,
      EstadoReserva.asistida => colores.info,
      EstadoReserva.finalizada => colores.neutro,
      EstadoReserva.cancelada => colores.peligro,
      EstadoReserva.desconocido => colores.aviso,
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(color: fondo, borderRadius: BorderRadius.circular(12)),
      child: Text(reserva.etiquetaEstado, style: TextStyle(color: frente, fontSize: 12, fontWeight: FontWeight.w700)),
    );
  }
}
