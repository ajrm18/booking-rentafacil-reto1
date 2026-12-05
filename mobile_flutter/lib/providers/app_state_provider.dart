import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/json_utils.dart';
import '../models/reserva_item.dart';
import '../models/servicio_item.dart';
import '../services/api_service.dart';

/// Estado global: sesión del cliente, catálogo y "Mis reservas".
/// No hay carrito: cada reserva es un POST atómico desde la pantalla de confirmación.
class AppStateProvider extends ChangeNotifier {
  static const _kToken = 'sesion.token';
  static const _kEmail = 'sesion.email';
  static const _kNombre = 'sesion.nombre';
  static const _kApellido = 'sesion.apellido';
  static const _kExpira = 'sesion.expira';

  // ---------------------------------------------------------------- Sesión
  SesionCliente? _sesion;
  bool _sesionCargada = false;

  SesionCliente? get sesion => _sesion;
  bool get sesionCargada => _sesionCargada;
  bool get autenticado => _sesion != null && _sesion!.vigente;

  /// Mensaje que se muestra en el login cuando la sesión expiró.
  String? avisoSesion;

  Future<void> cargarSesion() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final token = prefs.getString(_kToken);
      final expira = DateTime.tryParse(prefs.getString(_kExpira) ?? '');
      if (token != null && expira != null && DateTime.now().isBefore(expira)) {
        _sesion = SesionCliente(
          token: token,
          email: prefs.getString(_kEmail) ?? '',
          nombre: prefs.getString(_kNombre),
          apellido: prefs.getString(_kApellido),
          rol: 'client',
          expira: expira,
        );
        ApiService.token = token;
      }
    } catch (_) {
      // Sin almacenamiento local: se pide login de nuevo.
    }
    _sesionCargada = true;
    notifyListeners();
  }

  Future<void> login(String email, String password) async {
    final s = await ApiService.login(email, password);
    if (s.rol != 'client') {
      // La app es exclusiva del cliente final: el panel admin se queda en la web.
      throw const ApiException(403,
          'Esta app es solo para clientes. El personal de RentaFacil usa el panel web de administración.');
    }
    _sesion = s;
    ApiService.token = s.token;
    avisoSesion = null;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_kToken, s.token);
      await prefs.setString(_kEmail, s.email);
      if (s.nombre != null) await prefs.setString(_kNombre, s.nombre!);
      if (s.apellido != null) await prefs.setString(_kApellido, s.apellido!);
      await prefs.setString(_kExpira, s.expira.toIso8601String());
    } catch (_) {}
    notifyListeners();
  }

  Future<void> logout({String? aviso}) async {
    _sesion = null;
    ApiService.token = null;
    avisoSesion = aviso;
    _reservas = [];
    _errorReservas = null;
    _epoch++;
    try {
      final prefs = await SharedPreferences.getInstance();
      for (final k in const [_kToken, _kEmail, _kNombre, _kApellido, _kExpira]) {
        await prefs.remove(k);
      }
    } catch (_) {}
    notifyListeners();
  }

  /// Si el backend responde 401 (JWT vencido o inválido), se vuelve al login.
  Future<bool> manejarNoAutorizado(Object e) async {
    if (e is ApiException && e.noAutorizado) {
      await logout(aviso: 'Tu sesión expiró. Inicia sesión de nuevo.');
      return true;
    }
    return false;
  }

  // -------------------------------------------------------------- Catálogo
  List<VehiculoItem> _catalogo = [];
  bool _cargandoCatalogo = false;
  bool _catalogoEnCurso = false;
  String? _errorCatalogo;
  DateTime? _catalogoActualizado;

  /// Filtros del servidor (query params de GET /autos del contrato v3).
  String _filtroCategoria = 'ALL';
  String _filtroTransmision = 'ALL';

  /// Búsqueda local por marca/modelo sobre la lista ya recibida.
  String _busqueda = '';

  /// Versión de los filtros del catálogo: una respuesta pedida con filtros
  /// viejos (p. ej. el sondeo de 12 s en vuelo) se descarta (anti-stale).
  int _epochCatalogo = 0;

  List<VehiculoItem> get catalogo => _catalogo;
  bool get cargandoCatalogo => _cargandoCatalogo;
  String? get errorCatalogo => _errorCatalogo;
  DateTime? get catalogoActualizado => _catalogoActualizado;

  String get filtroCategoria => _filtroCategoria;
  String get filtroTransmision => _filtroTransmision;
  String get busqueda => _busqueda;
  bool get hayFiltros => _filtroCategoria != 'ALL' || _filtroTransmision != 'ALL' || _busqueda.trim().isNotEmpty;

  /// Catálogo que se muestra: lo que devolvió el servidor con los filtros,
  /// más la búsqueda local (sin distinguir mayúsculas ni tildes).
  List<VehiculoItem> get catalogoVisible {
    final q = normalizarBusqueda(_busqueda);
    if (q.isEmpty) return _catalogo;
    return _catalogo
        .where((v) => normalizarBusqueda([v.marca, v.modelo, v.nombre].whereType<String>().join(' ')).contains(q))
        .toList();
  }

  /// [silencioso]: sondeo de fondo; si falla conserva lo último real recibido.
  Future<void> cargarCatalogo({bool silencioso = false}) => _pedirCatalogo(silencioso: silencioso);

  Future<void> _pedirCatalogo({bool silencioso = false, bool forzar = false}) async {
    if (_catalogoEnCurso && !forzar) return; // no solapar peticiones con los mismos filtros
    final epoch = _epochCatalogo;
    _catalogoEnCurso = true;
    if (!silencioso) {
      _cargandoCatalogo = true;
      _errorCatalogo = null;
      notifyListeners();
    }
    try {
      final datos = await ApiService.getCatalogo(category: _filtroCategoria, transmission: _filtroTransmision);
      if (epoch != _epochCatalogo) return; // pedida con filtros viejos: se descarta
      _catalogo = datos;
      _errorCatalogo = null;
      _catalogoActualizado = DateTime.now();
    } catch (e) {
      if (epoch != _epochCatalogo) return;
      if (!silencioso) _errorCatalogo = 'No se pudo cargar el catálogo. ${ApiService.mensajeDeError(e)}';
    } finally {
      // Solo la petición vigente libera el indicador (la vieja no pisa a la nueva).
      if (epoch == _epochCatalogo) {
        _catalogoEnCurso = false;
        _cargandoCatalogo = false;
        notifyListeners();
      }
    }
  }

  /// Cambia los filtros del servidor y vuelve a pedir GET /autos. La lista
  /// actual se conserva en pantalla mientras llega la nueva.
  Future<void> aplicarFiltros({String? categoria, String? transmision}) {
    final nuevaCategoria = categoria ?? _filtroCategoria;
    final nuevaTransmision = transmision ?? _filtroTransmision;
    if (nuevaCategoria == _filtroCategoria && nuevaTransmision == _filtroTransmision) return Future.value();
    _filtroCategoria = nuevaCategoria;
    _filtroTransmision = nuevaTransmision;
    _epochCatalogo++;
    return _pedirCatalogo(forzar: true);
  }

  void cambiarBusqueda(String texto) {
    if (texto == _busqueda) return;
    _busqueda = texto;
    notifyListeners();
  }

  /// Quita todos los filtros; solo vuelve a pedir si había filtros del servidor.
  Future<void> limpiarFiltros() {
    _busqueda = '';
    if (_filtroCategoria == 'ALL' && _filtroTransmision == 'ALL') {
      notifyListeners();
      return Future.value();
    }
    return aplicarFiltros(categoria: 'ALL', transmision: 'ALL');
  }

  // ---------------------------------------------------------- Mis reservas
  List<ReservaItem> _reservas = [];
  bool _cargandoReservas = false;
  String? _errorReservas;
  bool _reservasCargadas = false;

  /// Versión del estado de reservas. Se incrementa al cancelar o refrescar y
  /// toda respuesta iniciada con un epoch anterior se descarta (anti-stale §6.C).
  int _epoch = 0;

  List<ReservaItem> get reservas => _reservas;
  bool get cargandoReservas => _cargandoReservas;
  String? get errorReservas => _errorReservas;
  bool get reservasCargadas => _reservasCargadas;

  Future<void> cargarReservas({bool silencioso = false}) async {
    if (!autenticado) return;
    final miEpoch = silencioso ? _epoch : ++_epoch;
    if (!silencioso) {
      _cargandoReservas = true;
      _errorReservas = null;
      notifyListeners();
    }
    try {
      final lista = await ApiService.getMisReservas();
      if (miEpoch != _epoch) return; // respuesta vieja: hubo una cancelación o un refresco después
      lista.sort((a, b) => (b.retiro ?? DateTime(0)).compareTo(a.retiro ?? DateTime(0)));
      _reservas = lista;
      _errorReservas = null;
      _reservasCargadas = true;
    } catch (e) {
      if (await manejarNoAutorizado(e)) return;
      if (miEpoch == _epoch && !silencioso) {
        _errorReservas = 'No se pudieron cargar tus reservas. ${ApiService.mensajeDeError(e)}';
      }
    } finally {
      if (miEpoch == _epoch) _cargandoReservas = false;
      notifyListeners();
    }
  }

  /// Cancela en el backend; si confirma, actualiza al instante y recarga desde la API.
  Future<Map<String, dynamic>> cancelar(ReservaItem r, {required String motivo, required String idempotencyKey}) async {
    try {
      final resp = await ApiService.cancelarReserva(
        r.pnr.isNotEmpty ? r.pnr : r.orderId,
        motivo: motivo,
        idempotencyKey: idempotencyKey,
      );
      _epoch++; // invalida cualquier sondeo en vuelo que todavía diga CONFIRMED
      final refund = resp['refund'];
      _reservas = [
        for (final x in _reservas)
          if (x.orderId == r.orderId)
            x.cancelada(
              refundId: refund is Map ? refund['refund_id']?.toString() : null,
              monto: toDouble(refund is Map ? refund['amount'] : null),
            )
          else
            x,
      ];
      notifyListeners();
      await cargarReservas(); // lo que el servidor registró
      return resp;
    } catch (e) {
      await manejarNoAutorizado(e);
      rethrow;
    }
  }

  /// Agrega o reemplaza una reserva recién creada (antes de recargar desde la API).
  void registrarReservaCreada(ReservaItem r) {
    _epoch++;
    _reservas = [r, ..._reservas.where((x) => x.orderId != r.orderId)];
    notifyListeners();
  }
}

/// Minúsculas y sin tildes, para buscar "citroen" y encontrar "Citroën".
String normalizarBusqueda(String texto) {
  const con = 'áàäâãéèëêíìïîóòöôõúùüûñç';
  const sin = 'aaaaaeeeeiiiiooooouuuunc';
  final b = StringBuffer();
  for (final r in texto.toLowerCase().trim().runes) {
    final c = String.fromCharCode(r);
    final i = con.indexOf(c);
    b.write(i >= 0 ? sin[i] : c);
  }
  return b.toString();
}
