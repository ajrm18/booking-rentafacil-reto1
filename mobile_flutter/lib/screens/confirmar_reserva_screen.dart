import 'dart:convert';

// Flutter 3.47+ mueve Material a package:material_ui, que exige intl ^0.20; la guía RDA3
// fija intl ^0.19.0, así que se mantiene la librería Material del SDK (sigue funcionando).
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../models/servicio_item.dart';
import '../providers/app_state_provider.dart';
import '../services/api_service.dart';
import '../widgets/comunes.dart';
import 'voucher_qr_screen.dart';

String _dosDigitos(int n) => n.toString().padLeft(2, '0');

/// Fecha estricta YYYY-MM-DD (contrato v3: `pickup_date` / `dropoff_date`).
String fechaContrato(DateTime f) => '${f.year.toString().padLeft(4, '0')}-${_dosDigitos(f.month)}-${_dosDigitos(f.day)}';

/// Hora HH:mm en franjas de 30 minutos (`pickup_time` / `dropoff_time`).
String horaContrato(DateTime f) => '${_dosDigitos(f.hour)}:${_dosDigitos(f.minute)}';

/// Confirmación de UNA reserva: datos del conductor y un único POST atómico a
/// `/autos/orders/create` con `Idempotency-Key` (no existe carrito).
class ConfirmarReservaScreen extends StatefulWidget {
  final VehiculoItem vehiculo;
  final DateTime retiro;
  final DateTime devolucion;
  final String cobertura;
  final int dias;
  final double? totalEstimado;

  const ConfirmarReservaScreen({
    super.key,
    required this.vehiculo,
    required this.retiro,
    required this.devolucion,
    required this.cobertura,
    required this.dias,
    required this.totalEstimado,
  });

  @override
  State<ConfirmarReservaScreen> createState() => _ConfirmarReservaScreenState();
}

class _ConfirmarReservaScreenState extends State<ConfirmarReservaScreen> {
  /// Una clave por apertura de la pantalla (guía §5.1). Se reutiliza en los
  /// reintentos y solo se renueva si el usuario cambia los datos enviados.
  String _idempotencyKey = ApiService.nuevaIdempotencyKey();
  String? _payloadDeLaClave;

  final _form = GlobalKey<FormState>();
  late final TextEditingController _nombre;
  late final TextEditingController _email;
  final _telefono = TextEditingController();
  final _licencia = TextEditingController();
  final _edad = TextEditingController();
  bool _enviando = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final s = context.read<AppStateProvider>().sesion;
    _nombre = TextEditingController(text: s?.nombreCompleto ?? '');
    _email = TextEditingController(text: s?.email ?? '');
  }

  @override
  void dispose() {
    for (final c in [_nombre, _email, _telefono, _licencia, _edad]) {
      c.dispose();
    }
    super.dispose();
  }

  Map<String, dynamic> _payload() => {
        'vehicle_id': widget.vehiculo.id,
        'pickup_date': fechaContrato(widget.retiro),
        'pickup_time': horaContrato(widget.retiro),
        'dropoff_date': fechaContrato(widget.devolucion),
        'dropoff_time': horaContrato(widget.devolucion),
        'tipo_cobertura': widget.cobertura,
        'driver': {
          'full_name': _nombre.text.trim(),
          'email': _email.text.trim(),
          'phone': _telefono.text.trim(),
          'license_number': _licencia.text.trim(),
          'age': int.tryParse(_edad.text.trim()),
        },
      };

  Future<void> _confirmar() async {
    if (_enviando) return; // evita el doble toque
    if (!(_form.currentState?.validate() ?? false)) return;
    final payload = _payload();
    final firma = jsonEncode(payload);
    // Cambio de datos tras un intento fallido = nueva intención de compra = nueva clave.
    if (_payloadDeLaClave != null && _payloadDeLaClave != firma) {
      _idempotencyKey = ApiService.nuevaIdempotencyKey();
    }
    _payloadDeLaClave = firma;

    setState(() {
      _enviando = true;
      _error = null;
    });
    final estado = context.read<AppStateProvider>();
    try {
      final creada = await ApiService.crearReserva(payload, idempotencyKey: _idempotencyKey);
      estado.registrarReservaCreada(creada.reserva);
      estado.cargarReservas(silencioso: true);
      if (!mounted) return;
      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute(builder: (_) => VoucherQrScreen(reserva: creada.reserva, recienCreada: true)),
        (r) => r.isFirst,
      );
    } catch (e) {
      if (await estado.manejarNoAutorizado(e)) {
        if (mounted) Navigator.of(context).popUntil((r) => r.isFirst);
        return;
      }
      String mensaje = ApiService.mensajeDeError(e);
      if (e is ApiException) {
        if (e.status == 409) mensaje = 'No disponible para esas fechas: $mensaje';
      } else {
        mensaje = '$mensaje\nPuedes reintentar: no se duplicará tu reserva.';
      }
      if (mounted) setState(() => _error = mensaje);
    } finally {
      if (mounted) setState(() => _enviando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final v = widget.vehiculo;
    final tema = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Confirmar reserva')),
      body: ListView(children: [
        ContenidoCentrado(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Form(
              key: _form,
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Card(
                  child: ListTile(
                    leading: ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: FotoVehiculo(url: v.fotoUrl, width: 64, height: 48, fit: BoxFit.contain),
                    ),
                    title: Text(v.nombre),
                    subtitle: Text(
                      'Retiro: ${formatoFechaHora(widget.retiro)}\n'
                      'Devolución: ${formatoFechaHora(widget.devolucion)}\n'
                      '${widget.dias} días · Cobertura ${widget.cobertura} · '
                      'Total estimado ${formatoMoneda(widget.totalEstimado, v.moneda)}',
                    ),
                    isThreeLine: true,
                  ),
                ),
                const SizedBox(height: 16),
                Text('Conductor principal', style: tema.textTheme.titleMedium),
                const SizedBox(height: 8),
                TextFormField(
                  controller: _nombre,
                  decoration: const InputDecoration(labelText: 'Nombre completo'),
                  textCapitalization: TextCapitalization.words,
                  validator: (x) => (x ?? '').trim().length < 3 ? 'Ingresa el nombre completo' : null,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _email,
                  decoration: const InputDecoration(labelText: 'Correo electrónico'),
                  keyboardType: TextInputType.emailAddress,
                  validator: (x) => RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch((x ?? '').trim())
                      ? null
                      : 'Correo no válido',
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _telefono,
                  decoration: const InputDecoration(labelText: 'Teléfono', hintText: '0987654321'),
                  keyboardType: TextInputType.phone,
                  inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9+]'))],
                  validator: (x) => (x ?? '').trim().length < 7 ? 'Ingresa un teléfono válido' : null,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _licencia,
                  decoration: const InputDecoration(labelText: 'Número de licencia'),
                  validator: (x) => (x ?? '').trim().length < 5 ? 'Ingresa el número de licencia' : null,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _edad,
                  decoration: const InputDecoration(labelText: 'Edad del conductor'),
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  validator: (x) {
                    final n = int.tryParse((x ?? '').trim());
                    if (n == null) return 'Ingresa la edad';
                    if (n < 18) return 'El conductor debe tener al menos 18 años';
                    if (n > 99) return 'Edad no válida';
                    return null;
                  },
                ),
                const SizedBox(height: 16),
                if (_error != null) ...[
                  Text(_error!, style: TextStyle(color: tema.colorScheme.error)),
                  const SizedBox(height: 12),
                ],
                FilledButton.icon(
                  onPressed: _enviando ? null : _confirmar,
                  icon: _enviando
                      ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.check),
                  label: Text(_enviando ? 'Confirmando...' : 'Confirmar reserva'),
                ),
                const SizedBox(height: 8),
                Text(
                  'Se enviará una sola reserva. Si la red falla, reintentar usa la misma '
                  'Idempotency-Key y el backend no la duplica.',
                  style: tema.textTheme.bodySmall,
                ),
              ]),
            ),
          ),
        ),
      ]),
    );
  }
}
