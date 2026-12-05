// ignore: deprecated_member_use
import 'package:flutter/material.dart';

/// Temas claro y oscuro de la app (Material 3). Ambos salen del MISMO color
/// semilla para que la marca se vea coherente en los dos modos.
class TemaApp {
  TemaApp._();

  static const Color semilla = Color(0xFF0B5FA5);

  static ThemeData claro() => _construir(Brightness.light);
  static ThemeData oscuro() => _construir(Brightness.dark);

  static ThemeData _construir(Brightness brillo) {
    final esquema = ColorScheme.fromSeed(seedColor: semilla, brightness: brillo);
    return ThemeData(
      useMaterial3: true,
      colorScheme: esquema,
      inputDecorationTheme: const InputDecorationTheme(border: OutlineInputBorder()),
      snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating),
      extensions: [ColoresEstado.para(esquema)],
    );
  }
}

/// Par fondo/texto con contraste garantizado (tonos "container" de M3).
typedef ParColor = ({Color fondo, Color frente});

/// Colores semánticos de estado (Disponible, En inspección, Confirmada...).
/// Se derivan con `ColorScheme.fromSeed` en el mismo brillo que el tema, así
/// en oscuro el fondo es tenue y el texto claro, y en claro al revés.
@immutable
class ColoresEstado extends ThemeExtension<ColoresEstado> {
  final ParColor exito;
  final ParColor aviso;
  final ParColor info;
  final ParColor peligro;
  final ParColor neutro;

  const ColoresEstado({
    required this.exito,
    required this.aviso,
    required this.info,
    required this.peligro,
    required this.neutro,
  });

  factory ColoresEstado.para(ColorScheme esquema) {
    ParColor tonal(Color semilla) {
      final e = ColorScheme.fromSeed(seedColor: semilla, brightness: esquema.brightness);
      return (fondo: e.primaryContainer, frente: e.onPrimaryContainer);
    }

    return ColoresEstado(
      exito: tonal(const Color(0xFF2E7D32)),
      aviso: tonal(const Color(0xFFF9A825)),
      info: tonal(const Color(0xFF1565C0)),
      peligro: (fondo: esquema.errorContainer, frente: esquema.onErrorContainer),
      neutro: (fondo: esquema.surfaceContainerHighest, frente: esquema.onSurfaceVariant),
    );
  }

  /// Colores del tema actual (con respaldo si el tema no trae la extensión).
  static ColoresEstado de(BuildContext context) {
    final tema = Theme.of(context);
    return tema.extension<ColoresEstado>() ?? ColoresEstado.para(tema.colorScheme);
  }

  @override
  ColoresEstado copyWith({ParColor? exito, ParColor? aviso, ParColor? info, ParColor? peligro, ParColor? neutro}) =>
      ColoresEstado(
        exito: exito ?? this.exito,
        aviso: aviso ?? this.aviso,
        info: info ?? this.info,
        peligro: peligro ?? this.peligro,
        neutro: neutro ?? this.neutro,
      );

  @override
  ColoresEstado lerp(ColoresEstado? other, double t) {
    if (other == null) return this;
    ParColor l(ParColor a, ParColor b) =>
        (fondo: Color.lerp(a.fondo, b.fondo, t)!, frente: Color.lerp(a.frente, b.frente, t)!);
    return ColoresEstado(
      exito: l(exito, other.exito),
      aviso: l(aviso, other.aviso),
      info: l(info, other.info),
      peligro: l(peligro, other.peligro),
      neutro: l(neutro, other.neutro),
    );
  }
}
