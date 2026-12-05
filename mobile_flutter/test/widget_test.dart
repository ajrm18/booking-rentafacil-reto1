// Flutter 3.47+ mueve Material a package:material_ui, que exige intl ^0.20; la guía RDA3
// fija intl ^0.19.0, así que se mantiene la librería Material del SDK (sigue funcionando).
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:mobile_flutter/config/tema_app.dart';
import 'package:mobile_flutter/models/json_utils.dart';
import 'package:mobile_flutter/models/reserva_item.dart';
import 'package:mobile_flutter/models/servicio_item.dart';
import 'package:mobile_flutter/providers/tema_provider.dart';
import 'package:mobile_flutter/screens/confirmar_reserva_screen.dart';
import 'package:mobile_flutter/screens/detalle_screen.dart';
import 'package:mobile_flutter/screens/voucher_qr_screen.dart';
import 'package:mobile_flutter/widgets/comunes.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';

// Fragmentos con la forma real de las respuestas de producción
// (GET /api/v3/autos y GET /api/v3/autos/orders, noviembre de 2026).
final Map<String, dynamic> autoReal = {
  'vehicle_id': 'VEH-1001',
  'marca': 'Chevrolet',
  'modelo': 'Sail',
  'anio': 2023,
  'categoria': 'ECONOMICO',
  'precio_diario': 25,
  'moneda': 'USD',
  'transmision': 'MANUAL',
  'combustible': 'gasolina',
  'asientos': 5,
  'puertas': 4,
  'proveedor': {'nombre': 'RentaFacil Prime', 'rating': 9},
  'agencia': {'depot_id': 3, 'nombre': 'Agencia Quito Centro Norte'},
  'estado': 'DISPONIBLE',
  'foto_url': 'https://upload.wikimedia.org/x.jpg',
  'images': ['https://upload.wikimedia.org/x.jpg'],
};

final Map<String, dynamic> ordenReal = {
  'order_id': '6930dc91-8188-4452-9cb5-a3da4b854f82',
  'pnr': 'RFA4CW5V',
  'status': 'CONFIRMED',
  'auto_id': 'VEH-1001',
  'tipo_cobertura': 'BASICA',
  'total_price': {'currency': 'USD', 'total': 50, 'desglose': {'dias': 2}},
  'voucher_qr_data': 'BOOKING-CAR-RFA4CW5V-VEH-1001-CONFIRMED',
  'vehiculo': {'marca': 'Chevrolet', 'modelo': 'Sail'},
  'recogida': {'fecha_hora': '2027-02-10T15:00:00.000Z', 'lugar': 'Agencia Quito Centro Norte'},
  'devolucion': {'fecha_hora': '2027-02-12T15:00:00.000Z'},
  'checkins': {
    'entrega': {'completado': false}
  },
  'pickup_date': '2027-02-10',
  'dropoff_date': '2027-02-12',
};

void main() {
  group('json_utils (deserialización tolerante)', () {
    test('toDouble acepta número, texto y objeto; null si no puede', () {
      expect(toDouble(45), 45.0);
      expect(toDouble('45.00'), 45.0);
      expect(toDouble(r'$1,250.50'), 1250.5);
      expect(toDouble({'total': 160.5}), 160.5);
      expect(toDouble(null), isNull);
      expect(toDouble(true), isNull);
    });

    test('extraerLista acepta [..] y {data: [..]}', () {
      expect(extraerLista([autoReal]).length, 1);
      expect(extraerLista({'total': 1, 'data': [autoReal]}).length, 1);
      expect(extraerLista({'otra': 1}), isEmpty);
    });
  });

  group('VehiculoItem', () {
    test('lee los campos reales del contrato v3', () {
      final v = VehiculoItem.fromJson(autoReal);
      expect(v.id, 'VEH-1001');
      expect(v.nombre, 'Chevrolet Sail');
      expect(v.precioDiario, 25);
      expect(v.anio, 2023);
      expect(v.asientos, 5);
      expect(v.ubicacion, 'Agencia Quito Centro Norte');
      expect(v.reservable, isTrue);
    });

    test('sin precio no inventa uno y no se puede reservar', () {
      final v = VehiculoItem.fromJson({...autoReal}..remove('precio_diario'));
      expect(v.precioDiario, isNull);
      expect(v.reservable, isFalse);
    });

    test('EN_LIMPIEZA bloquea la reserva', () {
      final v = VehiculoItem.fromJson({...autoReal, 'estado': 'EN_LIMPIEZA'});
      expect(v.enInspeccion, isTrue);
      expect(v.reservable, isFalse);
    });

    test('fotos: usa images[] si falta foto_url y normaliza URLs', () {
      final v = VehiculoItem.fromJson({
        'vehicle_id': 'VEH-X',
        'foto_url': null,
        'images': ['http://cdn.ejemplo.com/a.jpg', {'url': '/uploads/b.jpg'}, ''],
      });
      expect(v.imagenes, ['https://cdn.ejemplo.com/a.jpg', 'https://rentafacil-autos-api.azurewebsites.net/uploads/b.jpg']);
      expect(v.fotoUrl, 'https://cdn.ejemplo.com/a.jpg');
    });

    test('fotos: sin URL utilizable no inventa una', () {
      final v = VehiculoItem.fromJson({'vehicle_id': 'VEH-Y', 'foto_url': '', 'images': []});
      expect(v.fotoUrl, isNull);
      expect(resolverUrlImagen('//x.com/c.jpg'), 'https://x.com/c.jpg');
      expect(resolverUrlImagen('ftp://x.com/c.jpg'), isNull);
      expect(resolverUrlImagen('img/d.jpg', origen: 'https://api.test'), 'https://api.test/img/d.jpg');
    });
  });

  group('ReservaItem', () {
    test('lee PNR, total, QR y retiro real', () {
      final r = ReservaItem.fromJson(ordenReal);
      expect(r.pnr, 'RFA4CW5V');
      expect(r.total, 50);
      expect(r.contenidoQr, 'BOOKING-CAR-RFA4CW5V-VEH-1001-CONFIRMED');
      expect(r.retiro, DateTime.utc(2027, 2, 10, 15).toLocal());
      expect(r.vehiculoNombre, 'Chevrolet Sail');
    });

    test('QR usa el PNR si no viene voucher_qr_data', () {
      final r = ReservaItem.fromJson({...ordenReal}..remove('voucher_qr_data'));
      expect(r.contenidoQr, 'BOOKING-RESERVA:RFA4CW5V');
    });

    test('mapeo tolerante de estados', () {
      ReservaItem con(String s) => ReservaItem.fromJson({...ordenReal, 'status': s});
      expect(con('CANCELLED').estado, EstadoReserva.cancelada);
      expect(con('CONFIRMADO_ASISTIDO').estado, EstadoReserva.asistida);
      expect(con('COMPLETADA').estado, EstadoReserva.finalizada);
      expect(con('CONFIRMED').estado, EstadoReserva.confirmada);
      expect(con('ALGO_NUEVO').etiquetaEstado, 'ALGO_NUEVO');
    });

    test('regla de cancelación de 24 h', () {
      final r = ReservaItem.fromJson(ordenReal);
      final retiro = r.retiro!;
      expect(r.puedeCancelar(retiro.subtract(const Duration(hours: 25))), isTrue);
      expect(r.puedeCancelar(retiro.subtract(const Duration(hours: 24))), isTrue);
      expect(r.puedeCancelar(retiro.subtract(const Duration(hours: 23))), isFalse);
      expect(ReservaItem.fromJson({...ordenReal, 'status': 'CANCELLED'}).puedeCancelar(DateTime(2026)), isFalse);
      expect(ReservaItem.fromJson({...ordenReal, 'status': 'CONFIRMADO_ASISTIDO'}).puedeCancelar(DateTime(2026)),
          isFalse);
    });
  });

  group('Reglas del vertical AUTOS', () {
    test('días de renta = max(1, ceil(horas / 24))', () {
      final r = DateTime(2027, 6, 15, 10);
      expect(diasRenta(r, DateTime(2027, 6, 15, 18)), 1);
      expect(diasRenta(r, DateTime(2027, 6, 16, 10)), 1);
      expect(diasRenta(r, DateTime(2027, 6, 16, 10, 30)), 2);
      expect(diasRenta(r, DateTime(2027, 6, 17, 10)), 2);
    });

    test('horas en franjas de 30 minutos', () {
      expect(ajustarA30Minutos(DateTime(2027, 6, 15, 10, 7)), DateTime(2027, 6, 15, 10, 0));
      expect(ajustarA30Minutos(DateTime(2027, 6, 15, 10, 20)), DateTime(2027, 6, 15, 10, 30));
      expect(ajustarA30Minutos(DateTime(2027, 6, 15, 23, 50)), DateTime(2027, 6, 16, 0, 0));
    });

    test('fechas YYYY-MM-DD y horas HH:mm estrictas', () {
      expect(fechaContrato(DateTime(2027, 6, 5, 9, 30)), '2027-06-05');
      expect(horaContrato(DateTime(2027, 6, 5, 9, 30)), '09:30');
    });
  });

  testWidgets('estado vacío ofrece Reintentar (sin datos falsos)', (tester) async {
    var reintentos = 0;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: EstadoVacio(error: null, mensajeVacio: 'No hay vehículos', onReintentar: () async => reintentos++),
      ),
    ));
    expect(find.text('No hay vehículos'), findsOneWidget);
    await tester.tap(find.text('Reintentar'));
    expect(reintentos, 1);
  });

  group('Tema (claro / oscuro / sistema)', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));

    test('por defecto sigue al sistema', () async {
      expect(TemaProvider().modo, ThemeMode.system);
      expect((await TemaProvider.cargar()).modo, ThemeMode.system);
      expect(TemaProvider.modoDesdeTexto('valor-raro'), ThemeMode.system);
    });

    test('la preferencia se guarda y se vuelve a leer', () async {
      final temas = await TemaProvider.cargar();
      var avisos = 0;
      temas.addListener(() => avisos++);
      await temas.cambiar(ThemeMode.dark);
      expect(temas.modo, ThemeMode.dark);
      expect(avisos, 1, reason: 'el cambio se aplica al instante');
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(TemaProvider.clave), 'dark');
      expect((await TemaProvider.cargar()).modo, ThemeMode.dark);

      await temas.cambiar(ThemeMode.light);
      expect((await TemaProvider.cargar()).modo, ThemeMode.light);
      await temas.cambiar(ThemeMode.system);
      expect((await TemaProvider.cargar()).modo, ThemeMode.system);
    });

    test('claro y oscuro salen de la misma semilla', () {
      expect(TemaApp.claro().colorScheme.brightness, Brightness.light);
      expect(TemaApp.oscuro().colorScheme.brightness, Brightness.dark);
      expect(TemaApp.claro().colorScheme.primary,
          ColorScheme.fromSeed(seedColor: TemaApp.semilla).primary);
      expect(TemaApp.oscuro().colorScheme.primary,
          ColorScheme.fromSeed(seedColor: TemaApp.semilla, brightness: Brightness.dark).primary);
    });
  });

  testWidgets('voucher: QR negro sobre blanco también en tema oscuro', (tester) async {
    await initializeDateFormatting('es');
    await tester.pumpWidget(MaterialApp(
      theme: TemaApp.claro(),
      darkTheme: TemaApp.oscuro(),
      themeMode: ThemeMode.dark,
      home: VoucherQrScreen(reserva: ReservaItem.fromJson(ordenReal), recienCreada: true),
    ));
    await tester.pumpAndSettle();

    final contexto = tester.element(find.byType(VoucherQrScreen));
    expect(Theme.of(contexto).brightness, Brightness.dark);

    final fondo = tester.widget<Container>(find.byKey(const Key('voucher_qr_fondo')));
    expect(fondo.color, const Color(0xFFFFFFFF));
    expect((fondo.padding as EdgeInsets).left, greaterThan(0), reason: 'margen blanco alrededor');

    final qr = tester.widget<QrImageView>(find.byType(QrImageView));
    expect(qr.backgroundColor, const Color(0xFFFFFFFF));
    expect(qr.eyeStyle.color, const Color(0xFF000000));
    expect(qr.dataModuleStyle.color, const Color(0xFF000000));
  });
}
