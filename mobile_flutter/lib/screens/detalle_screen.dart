// Flutter 3.47+ mueve Material a package:material_ui, que exige intl ^0.20; la guía RDA3
// fija intl ^0.19.0, así que se mantiene la librería Material del SDK (sigue funcionando).
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../models/json_utils.dart';
import '../models/servicio_item.dart';
import '../services/api_service.dart';
import '../widgets/comunes.dart';
import 'confirmar_reserva_screen.dart';

/// Días de renta: `dias = max(1, ceil(horas / 24))` (guía RDA3 §7, AUTOS).
int diasRenta(DateTime retiro, DateTime devolucion) {
  final horas = devolucion.difference(retiro).inMinutes / 60;
  return horas <= 24 ? 1 : (horas / 24).ceil();
}

/// El contrato exige horas en franjas estrictas de 30 minutos (10:00, 10:30...).
DateTime ajustarA30Minutos(DateTime f) {
  final m = f.minute;
  if (m == 0 || m == 30) return DateTime(f.year, f.month, f.day, f.hour, m);
  if (m < 15) return DateTime(f.year, f.month, f.day, f.hour, 0);
  if (m < 45) return DateTime(f.year, f.month, f.day, f.hour, 30);
  return DateTime(f.year, f.month, f.day, f.hour + 1, 0); // DateTime normaliza 24:00
}

/// Opción de cobertura tal como la devuelve GET /autos/{id}/coberturas.
class OpcionCobertura {
  final String tipo; // BASICA | TOTAL
  final String nombre;
  final double? costoDiario;
  final double? deposito;
  const OpcionCobertura(this.tipo, this.nombre, this.costoDiario, this.deposito);
}

class DetalleScreen extends StatefulWidget {
  final VehiculoItem vehiculo;
  const DetalleScreen({super.key, required this.vehiculo});

  @override
  State<DetalleScreen> createState() => _DetalleScreenState();
}

class _DetalleScreenState extends State<DetalleScreen> {
  late VehiculoItem _v = widget.vehiculo;
  bool _actualizando = true;
  String? _avisoApi;
  List<OpcionCobertura> _coberturas = const [];
  String _cobertura = 'BASICA';
  DateTime? _retiro;
  DateTime? _devolucion;

  @override
  void initState() {
    super.initState();
    _refrescar();
  }

  /// Estado real del vehículo (GET /autos/{id}) y sus coberturas.
  Future<void> _refrescar() async {
    setState(() {
      _actualizando = true;
      _avisoApi = null;
    });
    try {
      final v = await ApiService.getVehiculo(_v.id);
      if (mounted) setState(() => _v = v);
    } on ApiException catch (e) {
      if (!mounted) return;
      if (e.code == 'VEHICLE_IN_CLEANING_COOLDOWN') {
        // El backend oculta el auto durante el cooldown de 2 h e informa cuándo vuelve.
        setState(() => _v = _v.enCooldownHasta(toDateTime(e.problema['disponible_desde'])));
      } else {
        setState(() => _avisoApi = e.mensaje);
      }
    } catch (e) {
      if (mounted) setState(() => _avisoApi = ApiService.mensajeDeError(e));
    }
    try {
      final opciones = await ApiService.getCoberturas(_v.id);
      final lista = <OpcionCobertura>[];
      for (final o in opciones) {
        final tipo = firstString(o, const ['tipo'])?.toUpperCase();
        if (tipo != 'BASICA' && tipo != 'TOTAL') continue;
        lista.add(OpcionCobertura(
          tipo!,
          firstString(o, const ['nombre']) ?? tipo,
          toDouble(o['costo_adicional_diario']),
          toDouble(o['deposito_garantia']),
        ));
      }
      if (mounted) setState(() => _coberturas = lista);
    } catch (_) {
      // Sin coberturas de la API se reserva con BASICA (valor por defecto del contrato).
    }
    if (mounted) setState(() => _actualizando = false);
  }

  Future<DateTime?> _elegirFechaHora({required String titulo, DateTime? actual, required DateTime minimo}) async {
    final hoy = DateTime.now();
    final inicial = actual ?? minimo;
    final fecha = await showDatePicker(
      context: context,
      initialDate: inicial.isBefore(minimo) ? minimo : inicial,
      firstDate: DateTime(minimo.year, minimo.month, minimo.day),
      lastDate: DateTime(hoy.year + 2, hoy.month, hoy.day),
      helpText: titulo,
      cancelText: 'Cancelar',
      confirmText: 'Aceptar',
      fieldLabelText: 'Fecha',
      errorFormatText: 'Formato de fecha no válido',
      errorInvalidText: 'Fecha fuera de rango',
    );
    if (fecha == null || !mounted) return null;
    final hora = await showTimePicker(
      context: context,
      initialTime: actual != null ? TimeOfDay.fromDateTime(actual) : const TimeOfDay(hour: 10, minute: 0),
      helpText: '$titulo · hora (00 o 30 min)',
      cancelText: 'Cancelar',
      confirmText: 'Aceptar',
      hourLabelText: 'Hora',
      minuteLabelText: 'Minuto',
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
        child: child!,
      ),
    );
    if (hora == null || !mounted) return null;
    final elegido = DateTime(fecha.year, fecha.month, fecha.day, hora.hour, hora.minute);
    final ajustado = ajustarA30Minutos(elegido);
    if (ajustado != elegido) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text('La hora se ajustó a ${formatoHora(ajustado)}: las reservas usan franjas de 30 minutos.'),
      ));
    }
    return ajustado;
  }

  Future<void> _elegirRetiro() async {
    final r = await _elegirFechaHora(titulo: 'Retiro', actual: _retiro, minimo: DateTime.now());
    if (r == null) return;
    setState(() {
      _retiro = r;
      if (_devolucion != null && !_devolucion!.isAfter(r)) _devolucion = null;
    });
  }

  Future<void> _elegirDevolucion() async {
    final base = _retiro ?? DateTime.now();
    final d = await _elegirFechaHora(
      titulo: 'Devolución',
      actual: _devolucion ?? base.add(const Duration(days: 2)),
      minimo: base,
    );
    if (d != null) setState(() => _devolucion = d);
  }

  String? get _errorFechas {
    if (_retiro == null || _devolucion == null) return null;
    if (!_retiro!.isAfter(DateTime.now())) return 'El retiro debe ser en el futuro.';
    if (!_devolucion!.isAfter(_retiro!)) return 'La devolución debe ser posterior al retiro.';
    return null;
  }

  OpcionCobertura? get _opcionSeleccionada {
    for (final o in _coberturas) {
      if (o.tipo == _cobertura) return o;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final v = _v;
    final tema = Theme.of(context);
    final fechasOk = _retiro != null && _devolucion != null && _errorFechas == null;
    final dias = fechasOk ? diasRenta(_retiro!, _devolucion!) : null;
    final precio = v.precioDiario;
    final costoCobertura = _opcionSeleccionada?.costoDiario ?? 0;
    final base = (dias != null && precio != null) ? dias * precio : null;
    final extraCobertura = dias != null ? dias * costoCobertura : null;
    final total = (base != null && extraCobertura != null) ? base + extraCobertura : null;
    final puedeReservar = v.reservable && fechasOk && total != null && !_actualizando;

    final ficha = <(IconData, String)>[
      if (v.anio != null) (Icons.calendar_today, 'Año ${v.anio}'),
      if (v.categoria != null) (Icons.category, v.categoria!),
      if (v.transmision != null) (Icons.settings, v.transmision!),
      if (v.combustible != null) (Icons.local_gas_station, v.combustible!),
      if (v.asientos != null) (Icons.airline_seat_recline_normal, '${v.asientos} pasajeros'),
      if (v.puertas != null) (Icons.door_front_door, '${v.puertas} puertas'),
    ];

    return Scaffold(
      appBar: AppBar(
        title: Text(v.nombre),
        actions: const [
          BotonMisReservas(),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _refrescar,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          children: [
            LayoutBuilder(builder: (context, c) {
              // Foto completa (contain, 16:10) y, si hay varias, PageView con puntos.
              final galeria = GaleriaFotos(urls: v.imagenes.isNotEmpty ? v.imagenes : [if (v.fotoUrl != null) v.fotoUrl!]);
              final datos = Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(v.nombre, style: tema.textTheme.headlineSmall),
                    const SizedBox(height: 6),
                    BadgeDisponibilidad(vehiculo: v),
                    const SizedBox(height: 8),
                    Text(
                      precio != null ? '${formatoMoneda(precio, v.moneda)} por día' : 'Precio no disponible',
                      style: tema.textTheme.titleLarge?.copyWith(color: tema.colorScheme.primary),
                    ),
                    if (v.proveedor != null || v.ubicacion != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text([v.proveedor, v.ubicacion].whereType<String>().join(' · '),
                            style: tema.textTheme.bodyMedium),
                      ),
                    if (_avisoApi != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text(_avisoApi!, style: TextStyle(color: tema.colorScheme.error)),
                      ),
                    const SizedBox(height: 12),
                    Wrap(spacing: 8, runSpacing: 8, children: [
                      for (final (icono, texto) in ficha) Chip(avatar: Icon(icono, size: 16), label: Text(texto)),
                    ]),
                    if (v.descripcion != null) ...[
                      const SizedBox(height: 12),
                      Text(v.descripcion!),
                    ],
                    const Divider(height: 32),
                    Text('Fechas de la renta', style: tema.textTheme.titleMedium),
                    const SizedBox(height: 8),
                    _SelectorFecha(
                      etiqueta: 'Retiro',
                      valor: _retiro,
                      icono: Icons.login,
                      onTap: v.reservable ? _elegirRetiro : null,
                    ),
                    const SizedBox(height: 8),
                    _SelectorFecha(
                      etiqueta: 'Devolución',
                      valor: _devolucion,
                      icono: Icons.logout,
                      onTap: v.reservable && _retiro != null ? _elegirDevolucion : null,
                    ),
                    if (_errorFechas != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text(_errorFechas!, style: TextStyle(color: tema.colorScheme.error)),
                      ),
                    if (_coberturas.isNotEmpty) ...[
                      const SizedBox(height: 16),
                      Text('Cobertura', style: tema.textTheme.titleMedium),
                      RadioGroup<String>(
                        groupValue: _cobertura,
                        onChanged: (x) {
                          if (v.reservable) setState(() => _cobertura = x ?? 'BASICA');
                        },
                        child: Column(children: [
                          for (final o in _coberturas)
                            RadioListTile<String>(
                              contentPadding: EdgeInsets.zero,
                              value: o.tipo,
                              enabled: v.reservable,
                              title: Text(o.nombre),
                              subtitle: Text([
                                o.costoDiario != null && o.costoDiario! > 0
                                    ? '+${formatoMoneda(o.costoDiario)} / día'
                                    : 'Sin costo adicional',
                                if (o.deposito != null) 'Depósito ${formatoMoneda(o.deposito)}',
                              ].join(' · ')),
                            ),
                        ]),
                      ),
                    ],
                    const Divider(height: 32),
                    Text('Desglose', style: tema.textTheme.titleMedium),
                    const SizedBox(height: 8),
                    if (!fechasOk)
                      const Text('Elige retiro y devolución para calcular el total.')
                    else ...[
                      _Fila('Días de renta', '$dias'),
                      _Fila('${formatoMoneda(precio, v.moneda)} × $dias días', formatoMoneda(base, v.moneda)),
                      _Fila('Cobertura $_cobertura', formatoMoneda(extraCobertura, v.moneda)),
                      const Divider(),
                      _Fila('Total estimado', formatoMoneda(total, v.moneda), destacado: true),
                      const SizedBox(height: 4),
                      Text('El total final se confirma al reservar (puede aplicar recargo por edad del conductor).',
                          style: tema.textTheme.bodySmall),
                    ],
                    const SizedBox(height: 16),
                    FilledButton.icon(
                      icon: const Icon(Icons.event_available),
                      onPressed: puedeReservar
                          ? () => Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (_) => ConfirmarReservaScreen(
                                    vehiculo: v,
                                    retiro: _retiro!,
                                    devolucion: _devolucion!,
                                    cobertura: _cobertura,
                                    dias: dias!,
                                    totalEstimado: total,
                                  ),
                                ),
                              )
                          : null,
                      label: Text(v.enInspeccion
                          ? 'No disponible: en inspección técnica'
                          : v.enMantenimiento
                              ? 'No disponible: en mantenimiento'
                              : 'Reservar'),
                    ),
                  ]),
                );
              final columnaFoto = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                galeria,
                if (_actualizando) const LinearProgressIndicator(),
              ]);
              // Tablet / computadora: foto a la izquierda y datos a la derecha.
              if (c.maxWidth >= 900) {
                return Align(
                  alignment: Alignment.topCenter,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 1200),
                    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Expanded(
                        child: Padding(padding: const EdgeInsets.fromLTRB(16, 16, 0, 16), child: columnaFoto),
                      ),
                      Expanded(child: datos),
                    ]),
                  ),
                );
              }
              // Celular: una columna centrada con ancho máximo ~700 px.
              return ContenidoCentrado(
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [columnaFoto, datos]),
              );
            }),
          ],
        ),
      ),
    );
  }
}

class _SelectorFecha extends StatelessWidget {
  final String etiqueta;
  final DateTime? valor;
  final IconData icono;
  final VoidCallback? onTap;
  const _SelectorFecha({required this.etiqueta, required this.valor, required this.icono, required this.onTap});

  @override
  Widget build(BuildContext context) => OutlinedButton.icon(
        style: OutlinedButton.styleFrom(alignment: Alignment.centerLeft, padding: const EdgeInsets.all(14)),
        onPressed: onTap,
        icon: Icon(icono),
        label: Text(valor == null ? '$etiqueta: elegir fecha y hora' : '$etiqueta: ${formatoFechaHora(valor)}'),
      );
}

class _Fila extends StatelessWidget {
  final String izquierda;
  final String derecha;
  final bool destacado;
  const _Fila(this.izquierda, this.derecha, {this.destacado = false});

  @override
  Widget build(BuildContext context) {
    final estilo = destacado ? Theme.of(context).textTheme.titleMedium : Theme.of(context).textTheme.bodyMedium;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(children: [
        Expanded(child: Text(izquierda, style: estilo)),
        Text(derecha, style: estilo),
      ]),
    );
  }
}
