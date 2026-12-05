// Flutter 3.47+ mueve Material a package:material_ui, que exige intl ^0.20; la guía RDA3
// fija intl ^0.19.0, así que se mantiene la librería Material del SDK (sigue funcionando).
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../config/tema_app.dart';
import '../models/reserva_item.dart';
import '../widgets/comunes.dart';

/// Colores fijos del QR, independientes del tema (requisito de legibilidad).
const Color colorFondoQr = Color(0xFFFFFFFF);
const Color colorModuloQr = Color(0xFF000000);

/// Voucher con QR para el check-in en mostrador. El contenido del QR es el
/// identificador real que devolvió el backend (`voucher_qr_data`, o el PNR).
class VoucherQrScreen extends StatelessWidget {
  final ReservaItem reserva;
  final bool recienCreada;
  const VoucherQrScreen({super.key, required this.reserva, this.recienCreada = false});

  @override
  Widget build(BuildContext context) {
    final r = reserva;
    final tema = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Voucher de reserva'),
        actions: [
          TextButton.icon(
            onPressed: () => Navigator.pushNamed(context, '/mis-reservas'),
            icon: const Icon(Icons.receipt_long),
            label: const Text('Mis Reservas'),
          ),
        ],
      ),
      body: ListView(children: [
        ContenidoCentrado(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(children: [
              if (recienCreada)
                Card(
                  color: ColoresEstado.de(context).exito.fondo,
                  child: ListTile(
                    textColor: ColoresEstado.de(context).exito.frente,
                    iconColor: ColoresEstado.de(context).exito.frente,
                    leading: const Icon(Icons.check_circle),
                    title: const Text('¡Reserva confirmada!'),
                    subtitle: const Text('Presenta este código en el mostrador al retirar el vehículo.'),
                  ),
                ),
              const SizedBox(height: 8),
              Text('Código de reserva (PNR)', style: tema.textTheme.bodyMedium),
              SelectableText(r.pnr, style: tema.textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.bold)),
              const SizedBox(height: 4),
              ChipEstadoReserva(reserva: r),
              const SizedBox(height: 16),
              // El QR SIEMPRE es negro sobre blanco con margen blanco (zona de
              // silencio), también en modo oscuro: invertido no lo leen los lectores.
              Container(
                key: const Key('voucher_qr_fondo'),
                color: colorFondoQr,
                padding: const EdgeInsets.all(16),
                child: QrImageView(
                  data: r.contenidoQr,
                  version: QrVersions.auto,
                  size: 220,
                  backgroundColor: colorFondoQr,
                  eyeStyle: const QrEyeStyle(eyeShape: QrEyeShape.square, color: colorModuloQr),
                  dataModuleStyle: const QrDataModuleStyle(dataModuleShape: QrDataModuleShape.square, color: colorModuloQr),
                  semanticsLabel: 'Código QR de la reserva ${r.pnr}',
                ),
              ),
              const SizedBox(height: 4),
              Text(r.contenidoQr, style: tema.textTheme.bodySmall, textAlign: TextAlign.center),
              const SizedBox(height: 16),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(children: [
                    _Dato('Vehículo', r.vehiculoNombre ?? r.vehicleId ?? '—'),
                    _Dato('Retiro', formatoFechaHora(r.retiro)),
                    _Dato('Devolución', formatoFechaHora(r.devolucion)),
                    if (r.lugarRetiro != null) _Dato('Lugar', r.lugarRetiro!),
                    if (r.cobertura != null) _Dato('Cobertura', r.cobertura!),
                    _Dato('Total', formatoMoneda(r.total, r.moneda)),
                    _Dato('ID de orden', r.orderId),
                    if (r.refundId != null) _Dato('Reembolso', '${r.refundId} · ${formatoMoneda(r.montoReembolsado)}'),
                  ]),
                ),
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: () async {
                  await Clipboard.setData(ClipboardData(text: r.pnr));
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('PNR copiado')));
                  }
                },
                icon: const Icon(Icons.copy),
                label: const Text('Copiar PNR'),
              ),
              TextButton(
                onPressed: () => Navigator.of(context).popUntil((route) => route.isFirst),
                child: const Text('Volver al catálogo'),
              ),
            ]),
          ),
        ),
      ]),
    );
  }
}

class _Dato extends StatelessWidget {
  final String etiqueta;
  final String valor;
  const _Dato(this.etiqueta, this.valor);

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(width: 110, child: Text(etiqueta, style: const TextStyle(fontWeight: FontWeight.w600))),
          Expanded(child: SelectableText(valor)),
        ]),
      );
}
