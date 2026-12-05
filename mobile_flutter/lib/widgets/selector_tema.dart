// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../providers/tema_provider.dart';

/// Menú de tres puntos de la AppBar con la opción "Tema".
/// Abre un diálogo (no una pantalla nueva) con Sistema / Claro / Oscuro.
class MenuOpciones extends StatelessWidget {
  const MenuOpciones({super.key});

  @override
  Widget build(BuildContext context) => PopupMenuButton<String>(
        tooltip: 'Más opciones',
        onSelected: (opcion) {
          if (opcion == 'tema') mostrarSelectorTema(context);
        },
        itemBuilder: (_) => const [
          PopupMenuItem(
            value: 'tema',
            child: ListTile(
              leading: Icon(Icons.brightness_6_outlined),
              title: Text('Tema'),
              contentPadding: EdgeInsets.zero,
            ),
          ),
        ],
      );
}

/// Diálogo con las 3 opciones; la elegida se aplica al instante y se guarda.
Future<void> mostrarSelectorTema(BuildContext context) {
  final temas = context.read<TemaProvider>();
  return showDialog<void>(
    context: context,
    builder: (dialogo) {
      final actual = dialogo.watch<TemaProvider>().modo;
      return SimpleDialog(
        title: const Text('Tema'),
        children: [
          for (final (modo, icono) in const [
            (ThemeMode.system, Icons.brightness_auto_outlined),
            (ThemeMode.light, Icons.light_mode_outlined),
            (ThemeMode.dark, Icons.dark_mode_outlined),
          ])
            SimpleDialogOption(
              onPressed: () {
                temas.cambiar(modo);
                Navigator.of(dialogo).pop();
              },
              child: Semantics(
                selected: modo == actual,
                child: Row(children: [
                  Icon(icono),
                  const SizedBox(width: 16),
                  Expanded(child: Text(TemaProvider.etiqueta(modo))),
                  if (modo == actual) Icon(Icons.check, color: Theme.of(dialogo).colorScheme.primary),
                ]),
              ),
            ),
        ],
      );
    },
  );
}
