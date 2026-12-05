import 'dart:async';

// Flutter 3.47+ mueve Material a package:material_ui, que exige intl ^0.20; la guía RDA3
// fija intl ^0.19.0, así que se mantiene la librería Material del SDK (sigue funcionando).
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../config/api_config.dart';
import '../providers/app_state_provider.dart';
import '../widgets/comunes.dart';
import '../widgets/filtros_catalogo.dart';
import '../widgets/selector_tema.dart';
import '../widgets/tarjeta_vehiculo.dart';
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
    // Lo recibido con los filtros del servidor + la búsqueda local por marca/modelo.
    final items = estado.catalogoVisible;
    final nombre = estado.sesion?.nombre;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Catálogo de autos'),
        actions: const [
          BotonMisReservas(),
          BotonCerrarSesion(),
          MenuOpciones(),
        ],
      ),
      body: Column(children: [
        // Filtros fijos arriba: siempre accesibles al hacer scroll de la lista.
        FiltrosCatalogo(
          categoria: estado.filtroCategoria,
          transmision: estado.filtroTransmision,
          busqueda: estado.busqueda,
          encontrados: items.length,
          hayFiltros: estado.hayFiltros,
          cargando: estado.cargandoCatalogo && estado.catalogo.isNotEmpty,
          onCategoria: (c) => estado.aplicarFiltros(categoria: c),
          onTransmision: (t) => estado.aplicarFiltros(transmision: t),
          onBusqueda: estado.cambiarBusqueda,
          onLimpiar: estado.limpiarFiltros,
        ),
        // Si falla la red con datos en pantalla, se avisa sin borrar la lista.
        if (estado.errorCatalogo != null && items.isNotEmpty)
          Material(
            color: Theme.of(context).colorScheme.errorContainer,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 8, 4),
              child: Row(children: [
                Expanded(
                  child: Text(estado.errorCatalogo!,
                      style: TextStyle(color: Theme.of(context).colorScheme.onErrorContainer)),
                ),
                TextButton(onPressed: estado.cargarCatalogo, child: const Text('Reintentar')),
              ]),
            ),
          ),
        Expanded(
          child: estado.cargandoCatalogo && estado.catalogo.isEmpty
              ? const Center(child: CircularProgressIndicator())
              : RefreshIndicator(
                  onRefresh: estado.cargarCatalogo,
                  child: Builder(builder: (context) {
                    if (items.isEmpty) {
                      return ListView(
                        physics: const AlwaysScrollableScrollPhysics(),
                        children: [
                          if (nombre != null)
                            Padding(
                              padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                              child: Text('Hola, $nombre.', style: Theme.of(context).textTheme.titleSmall),
                            ),
                          if (estado.errorCatalogo == null && estado.hayFiltros)
                            SinResultadosFiltros(onLimpiar: estado.limpiarFiltros)
                          else
                            EstadoVacio(
                              error: estado.errorCatalogo,
                              mensajeVacio: 'No hay vehículos disponibles en este momento.',
                              onReintentar: estado.cargarCatalogo,
                            ),
                        ],
                      );
                    }
                    // 1 / 2 / 3 / 4 columnas según el ancho (ver columnasCatalogo).
                    return GridCatalogo(items: items);
                  }),
                ),
        ),
      ]),
    );
  }
}
