// Flutter 3.47+ mueve Material a package:material_ui, que exige intl ^0.20; la guía RDA3
// fija intl ^0.19.0, así que se mantiene la librería Material del SDK (sigue funcionando).
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

/// Opciones de `category` del contrato v3 (GET /autos) con su etiqueta.
const List<(String, String)> opcionesCategoria = [
  ('ALL', 'Todos'),
  ('ECONOMICO', 'Económico'),
  ('COMPACTO', 'Compacto'),
  ('SUV', 'SUV'),
  ('PREMIUM', 'Premium'),
  ('VAN', 'Van'),
];

/// Opciones de `transmission` del contrato v3 (GET /autos) con su etiqueta.
const List<(String, String)> opcionesTransmision = [
  ('ALL', 'Todas'),
  ('MANUAL', 'Manual'),
  ('AUTOMATICO', 'Automático'),
];

/// Barra de filtros fija sobre la grilla del catálogo: buscador, chips de
/// categoría y transmisión (una selección por fila), contador y "Limpiar filtros".
/// En celular cada fila de chips se desliza en horizontal; desde 900 px se ven completas.
class FiltrosCatalogo extends StatefulWidget {
  final String categoria;
  final String transmision;
  final String busqueda;
  final int encontrados;
  final bool hayFiltros;
  final bool cargando;
  final ValueChanged<String> onCategoria;
  final ValueChanged<String> onTransmision;
  final ValueChanged<String> onBusqueda;
  final VoidCallback onLimpiar;

  const FiltrosCatalogo({
    super.key,
    required this.categoria,
    required this.transmision,
    required this.busqueda,
    required this.encontrados,
    required this.hayFiltros,
    required this.cargando,
    required this.onCategoria,
    required this.onTransmision,
    required this.onBusqueda,
    required this.onLimpiar,
  });

  @override
  State<FiltrosCatalogo> createState() => _FiltrosCatalogoState();
}

class _FiltrosCatalogoState extends State<FiltrosCatalogo> {
  late final TextEditingController _texto = TextEditingController(text: widget.busqueda);

  @override
  void didUpdateWidget(FiltrosCatalogo anterior) {
    super.didUpdateWidget(anterior);
    // "Limpiar filtros" vacía la búsqueda desde fuera: se refleja en el campo.
    if (widget.busqueda != _texto.text) _texto.text = widget.busqueda;
  }

  @override
  void dispose() {
    _texto.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    return LayoutBuilder(builder: (context, c) {
      final ancho = c.maxWidth >= 900;
      final buscador = TextField(
        key: const Key('buscador_catalogo'),
        controller: _texto,
        onChanged: (t) {
          widget.onBusqueda(t);
          setState(() {}); // muestra u oculta la [x]
        },
        textInputAction: TextInputAction.search,
        decoration: InputDecoration(
          isDense: true,
          hintText: 'Buscar marca o modelo...',
          prefixIcon: const Icon(Icons.search),
          suffixIcon: _texto.text.isEmpty
              ? null
              : IconButton(
                  tooltip: 'Borrar búsqueda',
                  icon: const Icon(Icons.close),
                  onPressed: () {
                    _texto.clear();
                    widget.onBusqueda('');
                    setState(() {});
                  },
                ),
        ),
      );
      final contador = Text(
        widget.encontrados == 1 ? '1 auto encontrado' : '${widget.encontrados} autos encontrados',
        style: tema.textTheme.bodyMedium?.copyWith(color: tema.colorScheme.onSurfaceVariant),
      );
      final limpiar = widget.hayFiltros
          ? TextButton(onPressed: widget.onLimpiar, child: const Text('Limpiar filtros'))
          : const SizedBox(height: 48);
      final chipsCategoria = _chips('categoria', opcionesCategoria, widget.categoria, widget.onCategoria);
      final chipsTransmision = _chips('transmision', opcionesTransmision, widget.transmision, widget.onTransmision);

      final List<Widget> filas;
      if (c.maxWidth < 600) {
        // Celular vertical: buscador, una fila deslizable por familia y contador.
        filas = [
          buscador,
          const SizedBox(height: 8),
          _fila('Categoría', chipsCategoria, completa: false),
          const SizedBox(height: 4),
          _fila('Transmisión', chipsTransmision, completa: false),
          Row(children: [Expanded(child: contador), limpiar]),
        ];
      } else {
        // Celular horizontal / tablet / computadora: menos filas para dejar
        // espacio a la lista; desde 900 px los chips se ven completos.
        filas = [
          Row(children: [
            Expanded(child: buscador),
            const SizedBox(width: 12),
            Flexible(child: contador),
            limpiar,
          ]),
          const SizedBox(height: 8),
          _fila(
            'Filtros',
            [...chipsCategoria, const _Separador(), ...chipsTransmision],
            completa: ancho,
          ),
          const SizedBox(height: 8),
        ];
      }
      return Material(
        color: tema.colorScheme.surface,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              ...filas,
              // Indicador sutil mientras llega la lista filtrada (la anterior sigue visible).
              SizedBox(
                height: 2,
                child: widget.cargando ? const LinearProgressIndicator(minHeight: 2) : null,
              ),
            ],
          ),
        ),
      );
    });
  }

  /// Chips de una sola selección (ChoiceChip M3: relleno y ✓ en el elegido).
  static List<Widget> _chips(String grupo, List<(String, String)> opciones, String seleccion, ValueChanged<String> onSeleccion) => [
        for (final (valor, texto) in opciones)
          ChoiceChip(
            key: Key('chip_${grupo}_$valor'),
            label: Text(texto, maxLines: 1, softWrap: false),
            selected: valor == seleccion,
            showCheckmark: true,
            onSelected: (_) => onSeleccion(valor),
          ),
      ];

  static Widget _fila(String etiqueta, List<Widget> chips, {required bool completa}) => Semantics(
        container: true,
        label: etiqueta,
        child: completa
            ? Wrap(spacing: 8, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: chips)
            : SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(children: [
                  for (final chip in chips) Padding(padding: const EdgeInsets.only(right: 8), child: chip),
                ]),
              ),
      );
}

class _Separador extends StatelessWidget {
  const _Separador();

  @override
  Widget build(BuildContext context) => Container(
        width: 1,
        height: 24,
        margin: const EdgeInsets.symmetric(horizontal: 4),
        color: Theme.of(context).colorScheme.outlineVariant,
      );
}

/// Estado vacío cuando los filtros no devuelven autos (nunca datos inventados).
class SinResultadosFiltros extends StatelessWidget {
  final VoidCallback onLimpiar;
  const SinResultadosFiltros({super.key, required this.onLimpiar});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(32),
      child: Column(children: [
        Icon(Icons.filter_alt_off_outlined, size: 48, color: Theme.of(context).colorScheme.onSurfaceVariant),
        const SizedBox(height: 12),
        const Text('No hay autos con estos filtros', textAlign: TextAlign.center),
        const SizedBox(height: 12),
        FilledButton.icon(onPressed: onLimpiar, icon: const Icon(Icons.filter_alt_off), label: const Text('Limpiar filtros')),
      ]),
    );
  }
}
