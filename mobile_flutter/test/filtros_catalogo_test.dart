import 'dart:async';
import 'dart:convert';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:mobile_flutter/config/tema_app.dart';
import 'package:mobile_flutter/providers/app_state_provider.dart';
import 'package:mobile_flutter/providers/tema_provider.dart';
import 'package:mobile_flutter/screens/catalogo_screen.dart';
import 'package:mobile_flutter/services/api_service.dart';
import 'package:mobile_flutter/widgets/filtros_catalogo.dart';
import 'package:provider/provider.dart';

Map<String, dynamic> _auto(String id, String marca, String modelo, String categoria, String transmision) => {
      'vehicle_id': id,
      'marca': marca,
      'modelo': modelo,
      'anio': 2024,
      'categoria': categoria,
      'transmision': transmision,
      'asientos': 5,
      'precio_diario': 40,
      'estado': 'DISPONIBLE',
      'foto_url': null,
    };

final _flota = [
  _auto('VEH-1', 'Toyota', 'RAV4', 'SUV', 'AUTOMATICO'),
  _auto('VEH-2', 'Hyundai', 'Tucson', 'SUV', 'AUTOMATICO'),
  _auto('VEH-3', 'Chevrolet', 'Sail', 'ECONOMICO', 'MANUAL'),
  _auto('VEH-4', 'Citroën', 'C3', 'COMPACTO', 'MANUAL'),
  _auto('VEH-5', 'Kia', 'Rio', 'ECONOMICO', 'AUTOMATICO'),
];

/// Peticiones recibidas por el backend simulado.
final List<Uri> _peticiones = [];

/// Backend simulado de GET /autos que filtra como el real (category / transmission).
http.Response _responder(Uri uri) {
  final cat = uri.queryParameters['category'];
  final trans = uri.queryParameters['transmission'];
  final data = _flota
      .where((a) => cat == null || a['categoria'] == cat)
      .where((a) => trans == null || a['transmision'] == trans)
      .toList();
  return http.Response.bytes(utf8.encode(jsonEncode({'total': data.length, 'limit': 500, 'data': data})), 200,
      headers: {'content-type': 'application/json; charset=utf-8'});
}

Future<AppStateProvider> _pintarCatalogo(WidgetTester tester, {double ancho = 360, double escala = 1}) async {
  tester.view.physicalSize = Size(ancho, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final estado = AppStateProvider();
  await tester.pumpWidget(MultiProvider(
    providers: [
      ChangeNotifierProvider.value(value: estado),
      ChangeNotifierProvider(create: (_) => TemaProvider()),
    ],
    child: MaterialApp(
      theme: TemaApp.claro(),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(escala)),
        child: child!,
      ),
      home: const CatalogoScreen(),
    ),
  ));
  await _esperar(tester);
  return estado;
}

Future<void> _esperar(WidgetTester tester) async {
  for (var i = 0; i < 5; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

/// Desmonta la pantalla para cancelar el Timer del sondeo de 12 s.
Future<void> _desmontar(WidgetTester tester) => tester.pumpWidget(const SizedBox());

Future<void> _tocar(WidgetTester tester, Key key) async {
  await tester.ensureVisible(find.byKey(key));
  await tester.tap(find.byKey(key));
  await _esperar(tester);
}

Map<String, String> get _ultimaQuery => _peticiones.last.queryParameters;

void main() {
  setUpAll(() => initializeDateFormatting('es'));
  setUp(() {
    _peticiones.clear();
    ApiService.cliente = MockClient((req) async {
      _peticiones.add(req.url);
      return _responder(req.url);
    });
  });

  testWidgets('cada chip de categoría envía su parámetro category', (tester) async {
    await _pintarCatalogo(tester);
    expect(_peticiones.single.path, endsWith('/autos'));
    expect(_ultimaQuery, isEmpty, reason: 'sin filtros no se envían parámetros');

    for (final (valor, _) in opcionesCategoria.skip(1)) {
      await _tocar(tester, Key('chip_categoria_$valor'));
      expect(_ultimaQuery, {'category': valor});
    }
    await _tocar(tester, const Key('chip_categoria_ALL'));
    expect(_ultimaQuery, isEmpty, reason: 'ALL = sin filtro');
    expect(tester.takeException(), isNull);
    await _desmontar(tester);
  });

  testWidgets('cada chip de transmisión envía transmission y se combina con category', (tester) async {
    await _pintarCatalogo(tester);
    await _tocar(tester, const Key('chip_transmision_MANUAL'));
    expect(_ultimaQuery, {'transmission': 'MANUAL'});
    await _tocar(tester, const Key('chip_transmision_AUTOMATICO'));
    expect(_ultimaQuery, {'transmission': 'AUTOMATICO'});
    await _tocar(tester, const Key('chip_categoria_SUV'));
    expect(_ultimaQuery, {'category': 'SUV', 'transmission': 'AUTOMATICO'});
    expect(find.text('2 autos encontrados'), findsOneWidget);
    await _tocar(tester, const Key('chip_transmision_ALL'));
    expect(_ultimaQuery, {'category': 'SUV'});
    await _desmontar(tester);
  });

  testWidgets('chip elegido: seleccionado y con ✓; solo uno por fila', (tester) async {
    await _pintarCatalogo(tester);
    await _tocar(tester, const Key('chip_categoria_SUV'));
    final suv = tester.widget<ChoiceChip>(find.byKey(const Key('chip_categoria_SUV')));
    expect(suv.selected, isTrue);
    expect(suv.showCheckmark, isTrue);
    final seleccionados = tester
        .widgetList<ChoiceChip>(find.byType(ChoiceChip))
        .where((c) => c.selected && (c.key as ValueKey<String>).value.startsWith('chip_categoria_'));
    expect(seleccionados, hasLength(1));
    await _desmontar(tester);
  });

  testWidgets('buscador: marca o modelo sin mayúsculas ni tildes, con [x] para borrar', (tester) async {
    await _pintarCatalogo(tester);
    await tester.enterText(find.byKey(const Key('buscador_catalogo')), 'CITROEN');
    await _esperar(tester);
    expect(find.text('Citroën C3'), findsOneWidget);
    expect(find.text('Toyota RAV4'), findsNothing);
    expect(find.text('1 auto encontrado'), findsOneWidget);
    expect(find.text('Limpiar filtros'), findsOneWidget);
    final peticionesAntes = _peticiones.length;

    await tester.enterText(find.byKey(const Key('buscador_catalogo')), 'rav');
    await _esperar(tester);
    expect(find.text('Toyota RAV4'), findsOneWidget);
    expect(_peticiones.length, peticionesAntes, reason: 'la búsqueda es local, no llama a la API');

    await tester.tap(find.byTooltip('Borrar búsqueda'));
    await _esperar(tester);
    expect(find.text('5 autos encontrados'), findsOneWidget);
    expect(find.text('Limpiar filtros'), findsNothing, reason: 'solo visible con filtros activos');
    await _desmontar(tester);
  });

  testWidgets('sin resultados: "No hay autos con estos filtros" con "Limpiar filtros"', (tester) async {
    await _pintarCatalogo(tester);
    await _tocar(tester, const Key('chip_categoria_VAN'));
    expect(find.text('No hay autos con estos filtros'), findsOneWidget);
    expect(find.text('0 autos encontrados'), findsOneWidget);

    await tester.tap(find.widgetWithText(FilledButton, 'Limpiar filtros'));
    await _esperar(tester);
    expect(_ultimaQuery, isEmpty);
    expect(find.text('No hay autos con estos filtros'), findsNothing);
    expect(find.text('5 autos encontrados'), findsOneWidget);
    await _desmontar(tester);
  });

  testWidgets('360 px con letra al 130 %: sin overflow', (tester) async {
    await _pintarCatalogo(tester, escala: 1.3);
    await _tocar(tester, const Key('chip_categoria_PREMIUM'));
    await tester.enterText(find.byKey(const Key('buscador_catalogo')), 'x');
    await _esperar(tester);
    expect(tester.takeException(), isNull);
    await _desmontar(tester);
  });

  for (final ancho in const [700.0, 1000.0]) {
    testWidgets('$ancho px: barra de filtros compacta sin overflow', (tester) async {
      await _pintarCatalogo(tester, ancho: ancho, escala: 1.3);
      await _tocar(tester, const Key('chip_transmision_MANUAL'));
      expect(tester.takeException(), isNull);
      expect(_ultimaQuery, {'transmission': 'MANUAL'});
      await _desmontar(tester);
    });
  }

  group('provider del catálogo', () {
    test('el sondeo y el refresco mantienen los filtros', () async {
      final estado = AppStateProvider();
      await estado.aplicarFiltros(categoria: 'SUV', transmision: 'AUTOMATICO');
      await estado.cargarCatalogo(silencioso: true);
      expect(_ultimaQuery, {'category': 'SUV', 'transmission': 'AUTOMATICO'});
      await estado.cargarCatalogo();
      expect(_ultimaQuery, {'category': 'SUV', 'transmission': 'AUTOMATICO'});
      expect(estado.catalogo.map((v) => v.id), ['VEH-1', 'VEH-2']);
    });

    test('una respuesta pedida con filtros viejos se descarta (epoch)', () async {
      final pendientes = <Completer<void>>[];
      ApiService.cliente = MockClient((req) async {
        _peticiones.add(req.url);
        final c = Completer<void>();
        pendientes.add(c);
        await c.future;
        return _responder(req.url);
      });
      final estado = AppStateProvider();
      final sondeoViejo = estado.cargarCatalogo(silencioso: true); // sin filtros, queda en vuelo
      await Future<void>.delayed(Duration.zero);
      final conFiltro = estado.aplicarFiltros(categoria: 'SUV');
      await Future<void>.delayed(Duration.zero);
      expect(pendientes, hasLength(2));

      pendientes[1].complete(); // llega primero la de SUV
      await conFiltro;
      pendientes[0].complete(); // luego la vieja (todos los autos)
      await sondeoViejo;

      expect(estado.catalogo.map((v) => v.id), ['VEH-1', 'VEH-2']);
      expect(estado.cargandoCatalogo, isFalse);
    });

    test('limpiarFiltros vuelve a ALL y borra la búsqueda', () async {
      final estado = AppStateProvider();
      await estado.aplicarFiltros(categoria: 'ECONOMICO');
      estado.cambiarBusqueda('kia');
      expect(estado.hayFiltros, isTrue);
      expect(estado.catalogoVisible.map((v) => v.id), ['VEH-5']);
      await estado.limpiarFiltros();
      expect(estado.hayFiltros, isFalse);
      expect(_ultimaQuery, isEmpty);
      expect(estado.catalogoVisible, hasLength(5));
    });

    test('normalizarBusqueda: minúsculas y sin tildes', () {
      expect(normalizarBusqueda('  Citroën ÁÉÍÓÚ Ñandú '), 'citroen aeiou nandu');
    });
  });
}
