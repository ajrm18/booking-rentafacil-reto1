// Flutter 3.47+ mueve Material a package:material_ui, que exige intl ^0.20; la guía RDA3
// fija intl ^0.19.0, así que se mantiene la librería Material del SDK (sigue funcionando).
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import 'models/servicio_item.dart';
import 'providers/app_state_provider.dart';
import 'screens/catalogo_screen.dart';
import 'screens/detalle_screen.dart';
import 'screens/login_screen.dart';
import 'screens/mis_reservas_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initializeDateFormatting('es');
  Intl.defaultLocale = 'es';
  runApp(
    ChangeNotifierProvider(
      create: (_) => AppStateProvider()..cargarSesion(),
      child: const RentaFacilApp(),
    ),
  );
}

class RentaFacilApp extends StatelessWidget {
  const RentaFacilApp({super.key});

  @override
  Widget build(BuildContext context) {
    final tema = ThemeData(
      useMaterial3: true,
      colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF0B5FA5)),
      inputDecorationTheme: const InputDecorationTheme(border: OutlineInputBorder()),
    );
    return MaterialApp(
      title: 'RentaFacil EC',
      debugShowCheckedModeBanner: false,
      theme: tema,
      // Navegación: Login → Catálogo → Detalle → Confirmación → Voucher,
      // con "Mis Reservas" en la AppBar. Sin BottomNavigationBar.
      home: const _Inicio(),
      onGenerateRoute: (settings) {
        switch (settings.name) {
          case '/mis-reservas':
            return MaterialPageRoute(builder: (_) => const MisReservasScreen(), settings: settings);
          case '/detalle':
            final v = settings.arguments;
            if (v is VehiculoItem) {
              return MaterialPageRoute(builder: (_) => DetalleScreen(vehiculo: v), settings: settings);
            }
            return null;
        }
        return null;
      },
    );
  }
}

/// Decide entre login y catálogo según la sesión guardada.
class _Inicio extends StatelessWidget {
  const _Inicio();

  @override
  Widget build(BuildContext context) {
    final estado = context.watch<AppStateProvider>();
    if (!estado.sesionCargada) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    return estado.autenticado ? const CatalogoScreen() : const LoginScreen();
  }
}
