// Helpers de deserialización tolerante (guía RDA3 §4.1). Nunca lanzan
// excepciones y nunca inventan valores: si un dato no se puede interpretar
// devuelven null y la pantalla decide cómo mostrar su ausencia.

/// Primer valor no vacío entre [keys], como texto. Ignora mapas y listas.
String? firstString(Map<String, dynamic> json, List<String> keys) {
  for (final k in keys) {
    final v = json[k];
    if (v == null || v is Map || v is List) continue;
    final s = v.toString().trim();
    if (s.isNotEmpty) return s;
  }
  return null;
}

/// Número desde 45, 45.5, "45.00", "$1,250.50" o {total|amount|adult|value: ...}.
/// Devuelve null si no se puede interpretar (NUNCA un valor inventado).
double? toDouble(dynamic v) {
  if (v == null || v is bool) return null;
  if (v is num) return v.toDouble();
  if (v is String) {
    final limpio = v.replaceAll(RegExp(r'[^0-9.\-]'), '');
    return double.tryParse(limpio);
  }
  if (v is Map) {
    for (final k in const ['total', 'amount', 'adult', 'value', 'precio', 'price']) {
      final r = toDouble(v[k]);
      if (r != null) return r;
    }
  }
  return null;
}

int? toInt(dynamic v) => toDouble(v)?.round();

/// true/false desde bool, "true"/"false", 1/0. null si no se puede interpretar.
bool? toBool(dynamic v) {
  if (v is bool) return v;
  if (v is num) return v != 0;
  if (v is String) {
    final s = v.trim().toLowerCase();
    if (s == 'true' || s == '1') return true;
    if (s == 'false' || s == '0') return false;
  }
  return null;
}

/// Fecha desde ISO 8601 ("2027-06-15", "2027-06-15T10:00:00.000Z"). Se devuelve
/// en hora local del dispositivo. null si no se puede interpretar.
DateTime? toDateTime(dynamic v) {
  if (v is! String || v.trim().isEmpty) return null;
  return DateTime.tryParse(v.trim())?.toLocal();
}

/// Submapa seguro: `json[key]` si es un mapa, si no null.
Map<String, dynamic>? mapOf(dynamic json, String key) {
  if (json is! Map) return null;
  final v = json[key];
  return v is Map ? Map<String, dynamic>.from(v) : null;
}

/// Lista de elementos desde `[...]`, `{data: [...]}`, `{items: [...]}` o `{results: [...]}`.
List<Map<String, dynamic>> extraerLista(dynamic decoded) {
  dynamic lista = decoded;
  if (decoded is Map) {
    lista = decoded['data'] ?? decoded['items'] ?? decoded['results'] ?? decoded['content'];
  }
  if (lista is! List) return const [];
  return lista.whereType<Map>().map((m) => Map<String, dynamic>.from(m)).toList();
}
