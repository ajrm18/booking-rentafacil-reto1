// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Preferencia de tema (Sistema / Claro / Oscuro) guardada en shared_preferences.
///
/// La preferencia se lee en `main()` ANTES de `runApp` (ver [TemaProvider.cargar])
/// para que el primer frame ya use el tema correcto, sin parpadeo.
class TemaProvider extends ChangeNotifier {
  static const String clave = 'tema_modo';

  ThemeMode _modo;
  TemaProvider([this._modo = ThemeMode.system]);

  ThemeMode get modo => _modo;

  /// Lee la preferencia guardada; [ThemeMode.system] si no hay o es inválida.
  static Future<TemaProvider> cargar() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return TemaProvider(modoDesdeTexto(prefs.getString(clave)));
    } catch (_) {
      return TemaProvider();
    }
  }

  /// Aplica el modo al instante (notifica a MaterialApp) y lo persiste.
  Future<void> cambiar(ThemeMode modo) async {
    if (modo == _modo) return;
    _modo = modo;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(clave, modo.name);
    } catch (_) {
      // Si no se puede guardar, el cambio sigue vigente en esta sesión.
    }
  }

  static ThemeMode modoDesdeTexto(String? texto) => switch (texto) {
        'light' => ThemeMode.light,
        'dark' => ThemeMode.dark,
        _ => ThemeMode.system,
      };

  static String etiqueta(ThemeMode modo) => switch (modo) {
        ThemeMode.system => 'Sistema',
        ThemeMode.light => 'Claro',
        ThemeMode.dark => 'Oscuro',
      };
}
