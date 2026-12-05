import 'dart:async';

// Flutter 3.47+ mueve Material a package:material_ui, que exige intl ^0.20; la guía RDA3
// fija intl ^0.19.0, así que se mantiene la librería Material del SDK (sigue funcionando).
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../config/api_config.dart';
import '../models/servicio_item.dart';
import '../providers/app_state_provider.dart';
import '../widgets/comunes.dart';
import '../widgets/selector_tema.dart';
import 'login_screen.dart';

/// Catálogo en vivo (GET /api/v3/autos): cuatro estados (cargando, error,
/// vacío, datos), Pull-to-Refresh y sondeo silencioso cada 12 s.
class CatalogoScreen extends StatefulWidget {
  const CatalogoScreen({super.key});

  @override
  State<CatalogoScreen> createState() => _CatalogoScreenState();
}

class _CatalogoScreenState extends State<CatalogoScreen> {
  Timer? _sondeo;

  @override
  void initState() {
    super.initState();
    final estado = context.read<AppStateProvider>();
    WidgetsBinding.instance.addPostFrameCallback((_) => estado.cargarCatalogo());
    // Sondeo silencioso: refleja lo que se crea en Azure sin recargar la app.
    _sondeo = Timer.periodic(ApiConfig.intervaloSondeo, (_) => estado.cargarCatalogo(silencioso: true));
  }

  @override
  void dispose() {
    _sondeo?.cancel(); // sin esto el Timer sigue llamando a la API tras salir
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final estado = context.watch<AppStateProvider>();
    final items = estado.catalogo;
    final nombre = estado.sesion?.nombre;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Catálogo de autos'),
        actions: [
          TextButton.icon(
            onPressed: () => Navigator.pushNamed(context, '/mis-reservas'),
            icon: const Icon(Icons.receipt_long),
            label: const Text('Mis Reservas'),
          ),
          const BotonCerrarSesion(),
          const MenuOpciones(),
        ],
      ),
      body: estado.cargandoCatalogo && items.isEmpty
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: estado.cargarCatalogo,
              child: LayoutBuilder(builder: (context, c) {
                final columnas = c.maxWidth >= 1100 ? 3 : (c.maxWidth >= 700 ? 2 : 1);
                final encabezado = Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                  child: Text(
                    [
                      if (nombre != null) 'Hola, $nombre.',
                      items.isEmpty ? '' : '${items.length} vehículos publicados',
                    ].where((s) => s.isNotEmpty).join(' '),
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                );
                if (items.isEmpty) {
                  return ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    children: [
                      encabezado,
                      EstadoVacio(
                        error: estado.errorCatalogo,
                        mensajeVacio: 'No hay vehículos disponibles en este momento.',
                        onReintentar: estado.cargarCatalogo,
                      ),
                    ],
                  );
                }
                return GridView.builder(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.all(12),
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: columnas,
                    mainAxisExtent: 136,
                    crossAxisSpacing: 8,
                    mainAxisSpacing: 8,
                  ),
                  itemCount: items.length,
                  itemBuilder: (context, i) => _TarjetaVehiculo(vehiculo: items[i]),
                );
              }),
            ),
    );
  }
}

class _TarjetaVehiculo extends StatelessWidget {
  final VehiculoItem vehiculo;
  const _TarjetaVehiculo({required this.vehiculo});

  @override
  Widget build(BuildContext context) {
    final v = vehiculo;
    final tema = Theme.of(context);
    final detalles = [
      if (v.anio != null) '${v.anio}',
      if (v.transmision != null) v.transmision!,
      if (v.asientos != null) '${v.asientos} pasajeros',
    ].join(' · ');
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => Navigator.pushNamed(context, '/detalle', arguments: v),
        child: Row(children: [
          FotoVehiculo(url: v.fotoUrl, width: 120, height: 136),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(v.nombre, style: tema.textTheme.titleMedium, maxLines: 1, overflow: TextOverflow.ellipsis),
                  if (detalles.isNotEmpty)
                    Text(detalles, style: tema.textTheme.bodySmall, maxLines: 1, overflow: TextOverflow.ellipsis),
                  Text(
                    v.precioDiario != null ? '${formatoMoneda(v.precioDiario, v.moneda)} / día' : 'Precio no disponible',
                    style: tema.textTheme.titleSmall?.copyWith(color: tema.colorScheme.primary),
                  ),
                  Row(children: [
                    Flexible(child: BadgeDisponibilidad(vehiculo: v)),
                    const Spacer(),
                    TextButton(
                      onPressed: () => Navigator.pushNamed(context, '/detalle', arguments: v),
                      child: const Text('Ver detalle'),
                    ),
                  ]),
                ],
              ),
            ),
          ),
        ]),
      ),
    );
  }
}
