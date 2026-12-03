import 'dart:async';

// Flutter 3.47+ mueve Material a package:material_ui, que exige intl ^0.20; la guía RDA3
// fija intl ^0.19.0, así que se mantiene la librería Material del SDK (sigue funcionando).
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../config/api_config.dart';
import '../models/reserva_item.dart';
import '../providers/app_state_provider.dart';
import '../services/api_service.dart';
import '../widgets/comunes.dart';
import 'login_screen.dart';
import 'voucher_qr_screen.dart';

/// Mis Reservas: GET /api/v3/autos/orders con el JWT del cliente (el backend
/// filtra por el dueño). Cancelación con la regla de 24 h y refresco inmediato.
class MisReservasScreen extends StatefulWidget {
  const MisReservasScreen({super.key});

  @override
  State<MisReservasScreen> createState() => _MisReservasScreenState();
}

class _MisReservasScreenState extends State<MisReservasScreen> {
  Timer? _sondeo;

  /// Una Idempotency-Key por reserva mientras dure la pantalla (reintentos de cancelación).
  final Map<String, String> _clavesCancelacion = {};
  final Set<String> _cancelando = {};

  @override
  void initState() {
    super.initState();
    final estado = context.read<AppStateProvider>();
    WidgetsBinding.instance.addPostFrameCallback((_) => estado.cargarReservas());
    _sondeo = Timer.periodic(ApiConfig.intervaloSondeo, (_) => estado.cargarReservas(silencioso: true));
  }

  @override
  void dispose() {
    _sondeo?.cancel();
    super.dispose();
  }

  Future<void> _cancelar(ReservaItem r) async {
    final motivo = await showDialog<String>(context: context, builder: (_) => _DialogoCancelar(reserva: r));
    if (motivo == null || !mounted) return;
    final estado = context.read<AppStateProvider>();
    final mensajero = ScaffoldMessenger.of(context);
    final clave = _clavesCancelacion.putIfAbsent(r.orderId, ApiService.nuevaIdempotencyKey);
    setState(() => _cancelando.add(r.orderId));
    try {
      final resp = await estado.cancelar(r, motivo: motivo, idempotencyKey: clave);
      _clavesCancelacion.remove(r.orderId);
      final refund = resp['refund'];
      mensajero.showSnackBar(SnackBar(
        content: Text('Reserva ${r.pnr} cancelada.'
            '${refund is Map && refund['refund_id'] != null ? ' Reembolso ${refund['refund_id']}.' : ''}'),
      ));
    } catch (e) {
      mensajero.showSnackBar(SnackBar(
        duration: const Duration(seconds: 6),
        content: Text('No se pudo cancelar: ${ApiService.mensajeDeError(e)}'),
      ));
    } finally {
      if (mounted) setState(() => _cancelando.remove(r.orderId));
    }
  }

  @override
  Widget build(BuildContext context) {
    final estado = context.watch<AppStateProvider>();
    final lista = estado.reservas;
    if (!estado.autenticado) {
      // La sesión expiró mientras la pantalla estaba abierta: volver al login.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) Navigator.of(context).popUntil((r) => r.isFirst);
      });
    }
    return Scaffold(
      appBar: AppBar(title: const Text('Mis Reservas'), actions: const [BotonCerrarSesion()]),
      body: estado.cargandoReservas && lista.isEmpty
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: estado.cargarReservas,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                children: [
                  ContenidoCentrado(
                    child: Column(children: [
                      if (lista.isEmpty)
                        EstadoVacio(
                          error: estado.errorReservas,
                          mensajeVacio: 'Todavía no tienes reservas.',
                          onReintentar: estado.cargarReservas,
                        )
                      else ...[
                        if (estado.errorReservas != null)
                          Padding(
                            padding: const EdgeInsets.all(12),
                            child: Text(estado.errorReservas!,
                                style: TextStyle(color: Theme.of(context).colorScheme.error)),
                          ),
                        for (final r in lista)
                          _TarjetaReserva(
                            reserva: r,
                            cancelando: _cancelando.contains(r.orderId),
                            onCancelar: () => _cancelar(r),
                          ),
                        const SizedBox(height: 24),
                      ],
                    ]),
                  ),
                ],
              ),
            ),
    );
  }
}

class _TarjetaReserva extends StatelessWidget {
  final ReservaItem reserva;
  final bool cancelando;
  final VoidCallback onCancelar;
  const _TarjetaReserva({required this.reserva, required this.cancelando, required this.onCancelar});

  @override
  Widget build(BuildContext context) {
    final r = reserva;
    final tema = Theme.of(context);
    final puede = r.puedeCancelar();
    String? motivoNoCancelable;
    if (!puede && r.estado == EstadoReserva.confirmada) {
      motivoNoCancelable = 'Ya no se puede cancelar: faltan menos de ${ApiConfig.horasMinimasCancelacion} h para el retiro.';
    }
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => VoucherQrScreen(reserva: r))),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(
                child: Text('PNR ${r.pnr}', style: tema.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold)),
              ),
              ChipEstadoReserva(reserva: r),
            ]),
            const SizedBox(height: 6),
            Text(r.vehiculoNombre ?? r.vehicleId ?? 'Vehículo'),
            Text('Retiro: ${formatoFechaHora(r.retiro)}', style: tema.textTheme.bodySmall),
            Text('Devolución: ${formatoFechaHora(r.devolucion)}', style: tema.textTheme.bodySmall),
            Text('Total: ${formatoMoneda(r.total, r.moneda)}', style: tema.textTheme.bodySmall),
            if (motivoNoCancelable != null)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(motivoNoCancelable, style: tema.textTheme.bodySmall?.copyWith(color: tema.colorScheme.error)),
              ),
            const SizedBox(height: 6),
            Row(children: [
              TextButton.icon(
                onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => VoucherQrScreen(reserva: r))),
                icon: const Icon(Icons.qr_code),
                label: const Text('Ver voucher'),
              ),
              const Spacer(),
              if (puede)
                OutlinedButton.icon(
                  onPressed: cancelando ? null : onCancelar,
                  style: OutlinedButton.styleFrom(foregroundColor: tema.colorScheme.error),
                  icon: cancelando
                      ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.cancel),
                  label: Text(cancelando ? 'Cancelando...' : 'Cancelar'),
                ),
            ]),
          ]),
        ),
      ),
    );
  }
}

class _DialogoCancelar extends StatefulWidget {
  final ReservaItem reserva;
  const _DialogoCancelar({required this.reserva});

  @override
  State<_DialogoCancelar> createState() => _DialogoCancelarState();
}

class _DialogoCancelarState extends State<_DialogoCancelar> {
  final _motivo = TextEditingController(text: 'Cancelación solicitada por el cliente desde la app móvil');

  @override
  void dispose() {
    _motivo.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text('¿Cancelar la reserva ${widget.reserva.pnr}?'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          const Text('Cancelando con al menos 24 h de anticipación se reembolsa el 100 %.'),
          const SizedBox(height: 12),
          TextField(controller: _motivo, decoration: const InputDecoration(labelText: 'Motivo'), maxLines: 2),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Volver')),
          FilledButton(
            onPressed: () {
              final m = _motivo.text.trim();
              Navigator.pop(context, m.isEmpty ? 'Cancelación solicitada por el cliente' : m);
            },
            child: const Text('Sí, cancelar'),
          ),
        ],
      );
}
