import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';

import '../models/hospital.dart';

/// Trouve les hôpitaux les plus proches d'une position.
class NearestHospitalService {
  /// Distance à vol d'oiseau (en mètres) entre deux points.
  static double distanceBetween(LatLng a, LatLng b) =>
      Geolocator.distanceBetween(
        a.latitude, a.longitude,
        b.latitude, b.longitude,
      );

  /// Calcule la distance de [me] à chaque hôpital, garde ceux qui sont à
  /// [radius] mètres ou moins, et les trie du plus proche au plus loin.
  /// Le premier élément de la liste est donc le plus proche.
  static List<Hospital> sortByDistance(
    LatLng me,
    List<Hospital> hospitals, {
    required num radius,
  }) {
    for (final h in hospitals) {
      h.distance = distanceBetween(me, h.position);
    }
    return hospitals.where((h) => h.distance <= radius).toList()
      ..sort((a, b) => a.distance.compareTo(b.distance));
  }
}
