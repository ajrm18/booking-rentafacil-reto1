// Flutter 3.47+ mueve Material a package:material_ui, que exige intl ^0.20; la guía RDA3
// fija intl ^0.19.0, así que se mantiene la librería Material del SDK (sigue funcionando).
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../models/servicio_item.dart';
import 'comunes.dart';

/// Ancho máximo del catálogo: en pantallas muy grandes no se estira.
const double anchoMaximoCatalogo = 1200;

/// Columnas del catálogo según el ancho disponible (breakpoints de diseño).
int columnasCatalogo(double ancho) {
  if (ancho >= 1200) return 4;
  if (ancho >= 900) return 3;
  if (ancho >= 600) return 2;
  return 1;
}

/// Cuadrícula responsiva del catálogo. Cada fila reparte el ancho en N
/// columnas iguales y toma el alto de su tarjeta más alta (IntrinsicHeight),
/// así el alto se adapta al contenido y al tamaño de letra del sistema sin
/// overflow. (Un GridView de Flutter exige un alto fijo por celda.)
/// Es scrollable siempre, para que funcione el Pull-to-Refresh del padre.
class GridCatalogo extends StatelessWidget {
  final List<VehiculoItem> items;
  final Widget? encabezado;
  const GridCatalogo({super.key, required this.items, this.encabezado});

  static const double _espacio = 12;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, c) {
      final columnas = columnasCatalogo(c.maxWidth);
      final filas = (items.length / columnas).ceil();
      final extra = encabezado != null ? 1 : 0;
      return ListView.builder(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.symmetric(vertical: _espacio),
        itemCount: filas + extra,
        itemBuilder: (context, i) {
          if (i < extra) return _centrado(encabezado!);
          final fila = i - extra;
          final desde = fila * columnas;
          return _centrado(
            Padding(
              padding: const EdgeInsets.fromLTRB(_espacio, 0, _espacio, _espacio),
              child: IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (var col = 0; col < columnas; col++) ...[
                      if (col > 0) const SizedBox(width: _espacio),
                      Expanded(
                        child: desde + col < items.length
                            ? TarjetaVehiculo(vehiculo: items[desde + col])
                            : const SizedBox.shrink(),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          );
        },
      );
    });
  }

  static Widget _centrado(Widget hijo) => Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: anchoMaximoCatalogo),
          child: hijo,
        ),
      );
}

/// Tarjeta del catálogo: foto 16:10 arriba (auto completo, sin recorte) y
/// datos debajo.
class TarjetaVehiculo extends StatelessWidget {
  final VehiculoItem vehiculo;
  const TarjetaVehiculo({super.key, required this.vehiculo});

  @override
  Widget build(BuildContext context) {
    final v = vehiculo;
    final tema = Theme.of(context);
    final detalles = [
      if (v.anio != null) '${v.anio}',
      if (v.transmision != null) v.transmision!,
      if (v.asientos != null) '${v.asientos} pasajeros',
    ].join(' · ');
    void abrir() => Navigator.pushNamed(context, '/detalle', arguments: v);
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: abrir,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AspectRatio(
              aspectRatio: 16 / 10,
              child: FotoVehiculo(url: v.fotoUrl, fit: BoxFit.contain),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(v.nombre, style: tema.textTheme.titleMedium, maxLines: 1, overflow: TextOverflow.ellipsis),
                  if (detalles.isNotEmpty)
                    Text(detalles, style: tema.textTheme.bodySmall, maxLines: 2, overflow: TextOverflow.ellipsis),
                  const SizedBox(height: 4),
                  Text(
                    v.precioDiario != null ? '${formatoMoneda(v.precioDiario, v.moneda)} / día' : 'Precio no disponible',
                    style: tema.textTheme.titleSmall?.copyWith(color: tema.colorScheme.primary),
                  ),
                ],
              ),
            ),
            const Spacer(),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
              // Wrap: si no caben en una línea, "Ver detalle" baja en vez de
              // aplastar el badge (antes salía "Dispo / nible").
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                runSpacing: 4,
                children: [
                  BadgeDisponibilidad(vehiculo: v),
                  TextButton(onPressed: abrir, child: const Text('Ver detalle')),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
