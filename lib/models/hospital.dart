import 'package:latlong2/latlong.dart';

class Hospital {
  final String name;
  final LatLng position;
  double distance; // en mètres, calculée plus tard

  Hospital({required this.name, required this.position, this.distance = 0});

  /// Construit un Hospital à partir d'un élément JSON d'Overpass.
  /// Renvoie `null` si l'élément n'a pas de coordonnées exploitables.
  static Hospital? tryFromJson(Map<String, dynamic> json) {
    // Un "node" a lat/lon directement, un "way" ou une "relation" a un "center".
    final center = json['center'];
    final lat = json['lat'] ?? (center is Map ? center['lat'] : null);
    final lon = json['lon'] ?? (center is Map ? center['lon'] : null);
    if (lat is! num || lon is! num) return null;

    final tags = json['tags'];
    final name = tags is Map ? tags['name'] : null;

    return Hospital(
      name: name is String && name.isNotEmpty ? name : 'Hôpital sans nom',
      position: LatLng(lat.toDouble(), lon.toDouble()),
    );
  }

  /// Construit un Hospital à partir d'un résultat Nominatim (format jsonv2).
  /// Renvoie `null` si les coordonnées sont absentes ou invalides.
  static Hospital? tryFromNominatim(Map<String, dynamic> json) {
    final lat = double.tryParse('${json['lat']}');
    final lon = double.tryParse('${json['lon']}');
    if (lat == null || lon == null) return null;

    final name = json['name'];
    return Hospital(
      name: name is String && name.isNotEmpty ? name : 'Hôpital sans nom',
      position: LatLng(lat, lon),
    );
  }
}
