// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:mobile_flutter/config/tema_app.dart';
import 'package:mobile_flutter/models/servicio_item.dart';
import 'package:mobile_flutter/widgets/comunes.dart';
import 'package:mobile_flutter/widgets/tarjeta_vehiculo.dart';

/// 9 vehículos con nombres y estados de largo variable (incluye el badge más
/// largo, "En inspección técnica — disponible a las HH:mm").
List<VehiculoItem> _vehiculos() => [
      for (var i = 0; i < 9; i++)
        VehiculoItem.fromJson({
          'vehicle_id': 'VEH-$i',
          'marca': i.isEven ? 'Chevrolet' : 'Mercedes-Benz',
          'modelo': i.isEven ? 'Sail' : 'C 200 AVANTGARDE Edición Especial Larga',
          'anio': 2023,
          'transmision': 'AUTOMATICO',
          'asientos': 5,
          'precio_diario': 25 + i,
          'estado': i == 1 ? 'EN_LIMPIEZA' : (i == 2 ? 'EN_MANTENIMIENTO' : 'DISPONIBLE'),
          if (i == 1) 'cleaning_cooldown': {'activo': true, 'fin_cooldown': '2027-01-01T15:30:00Z'},
          'foto_url': null,
        }),
    ];

Future<void> _pintar(WidgetTester tester, double ancho, {double alto = 900, double escalaTexto = 1}) async {
  tester.view.physicalSize = Size(ancho, alto);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(
    theme: TemaApp.claro(),
    home: MediaQuery(
      data: MediaQueryData(size: Size(ancho, alto), textScaler: TextScaler.linear(escalaTexto)),
      child: Scaffold(body: GridCatalogo(items: _vehiculos())),
    ),
  ));
  await tester.pump();
}

/// Columnas reales = posiciones X distintas de las tarjetas de la primera fila.
int _columnasPintadas(WidgetTester tester) {
  final tarjetas = find.byType(TarjetaVehiculo);
  final primeraY = tester.getTopLeft(tarjetas.first).dy;
  return tarjetas
      .evaluate()
      .map((e) => tester.getTopLeft(find.byWidget(e.widget)))
      .where((p) => (p.dy - primeraY).abs() < 1)
      .map((p) => p.dx.round())
      .toSet()
      .length;
}

void main() {
  setUpAll(() => initializeDateFormatting('es'));

  test('breakpoints: <600 → 1, 600-899 → 2, 900-1199 → 3, ≥1200 → 4', () {
    expect(columnasCatalogo(360), 1);
    expect(columnasCatalogo(599), 1);
    expect(columnasCatalogo(600), 2);
    expect(columnasCatalogo(899), 2);
    expect(columnasCatalogo(900), 3);
    expect(columnasCatalogo(1199), 3);
    expect(columnasCatalogo(1200), 4);
  });

  for (final (ancho, columnas) in const [(360.0, 1), (700.0, 2), (1000.0, 3), (1400.0, 4)]) {
    testWidgets('catálogo a $ancho px: $columnas columna(s) y sin overflow', (tester) async {
      await _pintar(tester, ancho);
      expect(tester.takeException(), isNull);
      expect(_columnasPintadas(tester), columnas);
    });
  }

  testWidgets('a 1400 px el contenido no pasa de 1200 px y queda centrado', (tester) async {
    await _pintar(tester, 1400);
    final tarjetas = find.byType(TarjetaVehiculo).evaluate().toList();
    final izquierda = tester.getTopLeft(find.byWidget(tarjetas.first.widget)).dx;
    final derecha = tester.getTopRight(find.byWidget(tarjetas[3].widget)).dx;
    expect(derecha - izquierda, lessThanOrEqualTo(anchoMaximoCatalogo));
    expect(izquierda, greaterThanOrEqualTo(100));
  });

  testWidgets('letra del sistema al 200 % en celular: sin overflow', (tester) async {
    await _pintar(tester, 360, alto: 780, escalaTexto: 2);
    expect(tester.takeException(), isNull);
    expect(_columnasPintadas(tester), 1);
  });

  testWidgets('celular horizontal (780 x 360): 2 columnas sin overflow', (tester) async {
    await _pintar(tester, 780, alto: 360);
    expect(tester.takeException(), isNull);
    expect(_columnasPintadas(tester), 2);
  });

  testWidgets('tarjeta: foto 16:10 sin recorte (BoxFit.contain)', (tester) async {
    await _pintar(tester, 360);
    final foto = tester.widget<FotoVehiculo>(find.byType(FotoVehiculo).first);
    expect(foto.fit, BoxFit.contain);
    final caja = tester.getSize(find.byType(FotoVehiculo).first);
    expect(caja.width / caja.height, closeTo(1.6, 0.01));
  });

  testWidgets('galería: varias fotos → PageView con un punto por foto', (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(child: GaleriaFotos(urls: ['https://x.test/a.jpg', 'https://x.test/b.jpg', 'https://x.test/c.jpg'])),
      ),
    ));
    await tester.pump();
    expect(find.byType(PageView), findsOneWidget);
    expect(find.byType(AnimatedContainer), findsNWidgets(3));
  });
}
