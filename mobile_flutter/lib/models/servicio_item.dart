import '../config/api_config.dart';
import 'json_utils.dart';

/// Normaliza la URL de una foto como la usa el navegador en la web:
/// - absoluta https: se usa tal cual;
/// - absoluta http: se pasa a https (Android bloquea cleartext);
/// - protocolo relativo (`//host/...`): se completa con https;
/// - relativa (`/uploads/...`): se resuelve contra el origen de la API.
/// Devuelve null si no hay URL utilizable (la UI muestra "imagen no disponible").
String? resolverUrlImagen(String? cruda, {String? origen}) {
  final url = cruda?.trim();
  if (url == null || url.isEmpty) return null;
  if (url.startsWith('https://')) return url;
  if (url.startsWith('http://')) return 'https://${url.substring(7)}';
  if (url.startsWith('//')) return 'https:$url';
  if (url.contains('://') || url.startsWith('data:')) return null;
  final base = origen ?? ApiConfig.origen;
  if (base.isEmpty) return null;
  return Uri.parse('$base/').resolve(url).toString();
}

/// Vehículo del catálogo (schema `AutoVehiculoCardV2` del contrato v3).
/// Es el "ServicioItem" de la guía RDA3 adaptado al vertical AUTOS.
class VehiculoItem {
  final String id;
  final String? marca;
  final String? modelo;
  final int? anio;
  final String? categoria;

  /// null = "Precio no disponible" (nunca se inventa un precio).
  final double? precioDiario;
  final String moneda;

  /// Uno de los 6 estados del contrato: DISPONIBLE, RESERVADO,
  /// LISTO_PARA_ENTREGAR, ENTREGADO, EN_LIMPIEZA, EN_MANTENIMIENTO.
  final String? estado;
  final String? fotoUrl;
  final List<String> imagenes;
  final int? asientos;
  final int? puertas;
  final String? transmision;
  final String? combustible;
  final String? proveedor;
  final String? ubicacion;
  final String? descripcion;

  /// Cooldown de limpieza informado por la API (`cleaning_cooldown`).
  final bool cooldownActivo;
  final DateTime? finCooldown;

  const VehiculoItem({
    required this.id,
    this.marca,
    this.modelo,
    this.anio,
    this.categoria,
    this.precioDiario,
    this.moneda = 'USD',
    this.estado,
    this.fotoUrl,
    this.imagenes = const [],
    this.asientos,
    this.puertas,
    this.transmision,
    this.combustible,
    this.proveedor,
    this.ubicacion,
    this.descripcion,
    this.cooldownActivo = false,
    this.finCooldown,
  });

  factory VehiculoItem.fromJson(Map<String, dynamic> json) {
    final id = firstString(json, const ['vehicle_id', 'auto_id', 'id', '_id', 'vehiculo_id']) ?? '';

    final precio = toDouble(json['precio_diario'] ?? json['daily_price'] ?? json['precio_por_dia'] ?? json['precio']);

    // Fotos: lista de textos, lista de {url} o campo directo.
    final imagenes = <String>[];
    final fotos = json['images'] ?? json['fotos'] ?? json['imagenes'] ?? json['photos'];
    if (fotos is List) {
      for (final f in fotos) {
        final url = resolverUrlImagen(f is Map ? (f['url'] ?? f['image_url'])?.toString() : f?.toString());
        if (url != null && !imagenes.contains(url)) imagenes.add(url);
      }
    }
    // foto_url es la principal; si falta o no es utilizable se usa images[0].
    final foto = resolverUrlImagen(firstString(json, const ['foto_url', 'imagen_url', 'image_url', 'main_image_url'])) ??
        (imagenes.isNotEmpty ? imagenes.first : null);

    final prov = mapOf(json, 'proveedor');
    final agencia = mapOf(json, 'agencia');
    final cooldown = mapOf(json, 'cleaning_cooldown') ?? mapOf(json, 'cooldown_info');

    return VehiculoItem(
      id: id,
      marca: firstString(json, const ['marca', 'brand', 'make']),
      modelo: firstString(json, const ['modelo', 'model']),
      anio: toInt(json['anio'] ?? json['year'] ?? json['año']),
      categoria: firstString(json, const ['categoria', 'category', 'car_type']),
      precioDiario: precio != null && precio > 0 ? precio : null,
      moneda: firstString(json, const ['moneda', 'currency']) ?? 'USD',
      estado: firstString(json, const ['estado', 'status', 'estado_operativo'])?.toUpperCase(),
      fotoUrl: foto,
      imagenes: imagenes,
      asientos: toInt(json['asientos'] ?? json['seats'] ?? json['capacidad_pasajeros']),
      puertas: toInt(json['puertas'] ?? json['doors']),
      transmision: firstString(json, const ['transmision', 'transmission']),
      combustible: firstString(json, const ['combustible', 'fuel_type', 'fuel']),
      proveedor: prov != null ? firstString(prov, const ['nombre', 'name']) : firstString(json, const ['proveedor']),
      ubicacion: (agencia != null ? firstString(agencia, const ['nombre', 'name']) : null) ??
          (prov != null ? firstString(prov, const ['ubicacion']) : null),
      descripcion: firstString(json, const ['descripcion', 'description']),
      cooldownActivo: cooldown != null && (toBool(cooldown['activo']) ?? false),
      finCooldown: cooldown != null ? toDateTime(cooldown['fin_cooldown']) : null,
    );
  }

  String get nombre {
    final partes = [marca, modelo].whereType<String>().join(' ');
    return partes.isEmpty ? 'Vehículo $id' : partes;
  }

  /// En limpieza/inspección técnica según lo que informa la API.
  bool get enInspeccion => estado == 'EN_LIMPIEZA' || cooldownActivo;

  bool get enMantenimiento => estado == 'EN_MANTENIMIENTO';

  /// La app solo ofrece "Reservar" si la API no informa un bloqueo operativo.
  /// RESERVADO no bloquea: en v3 la reserva se bloquea por rango de fechas y el
  /// backend responde 409 si las fechas elegidas se cruzan.
  bool get reservable => id.isNotEmpty && precioDiario != null && !enInspeccion && !enMantenimiento;

  /// Copia marcada en inspección (cuando GET /autos/{id} responde
  /// 404 VEHICLE_IN_CLEANING_COOLDOWN con `disponible_desde`).
  VehiculoItem enCooldownHasta(DateTime? fin) => VehiculoItem(
        id: id,
        marca: marca,
        modelo: modelo,
        anio: anio,
        categoria: categoria,
        precioDiario: precioDiario,
        moneda: moneda,
        estado: 'EN_LIMPIEZA',
        fotoUrl: fotoUrl,
        imagenes: imagenes,
        asientos: asientos,
        puertas: puertas,
        transmision: transmision,
        combustible: combustible,
        proveedor: proveedor,
        ubicacion: ubicacion,
        descripcion: descripcion,
        cooldownActivo: true,
        finCooldown: fin,
      );
}
