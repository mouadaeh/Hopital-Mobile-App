import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

import '../models/hospital.dart';
import 'nearest_hospital_service.dart';

/// Rectangle géographique (sud, ouest, nord, est).
typedef _Box = ({double south, double west, double north, double east});

class HospitalService {
  static const _userAgent = 'hopital_app (student project)';

  // Serveurs Overpass publics : souvent surchargés, on les interroge en
  // parallèle et on garde la première réponse valide.
  static const _overpassServers = [
    'https://overpass-api.de/api/interpreter',
    'https://maps.mail.ru/osm/tools/overpass/api/interpreter',
    'https://overpass.kumi.systems/api/interpreter',
    'https://overpass.private.coffee/api/interpreter',
  ];

  static const _nominatimUrl = 'https://nominatim.openstreetmap.org/search';

  /// Temps laissé à Overpass (plus complet) avant de se contenter de
  /// Nominatim (plus rapide, mais limité à 40 résultats).
  static const _overpassGrace = Duration(seconds: 10);

  /// Hôpitaux dans un rayon donné (mètres), triés du plus proche au plus loin.
  static Future<List<Hospital>> getNearby(LatLng me, {int radius = 10000}) async {
    final box = _boundingBox(me, radius);

    // Les deux sources partent en même temps.
    final overpass = _fromOverpass(box);
    final nominatim = _fromNominatim(box);
    // Évite qu'une erreur non attendue soit signalée comme "non gérée".
    overpass.ignore();
    nominatim.ignore();

    List<Hospital>? hospitals;
    try {
      hospitals = await overpass.timeout(_overpassGrace);
    } catch (_) {
      // Overpass est lent ou en panne : on regarde ce que Nominatim a trouvé.
      List<Hospital>? fallback;
      try {
        fallback = await nominatim;
      } catch (e) {
        debugPrint('Nominatim → ERREUR : $e');
      }

      if (fallback != null && fallback.isNotEmpty) {
        hospitals = fallback;
      } else {
        // Rien côté Nominatim : on laisse encore une chance à Overpass.
        try {
          hospitals = await overpass;
        } catch (e) {
          debugPrint('Overpass → ERREUR : $e');
          hospitals = fallback; // liste vide si Nominatim a répondu
        }
      }
    }

    if (hospitals == null) {
      throw Exception('Serveurs indisponibles, réessaie plus tard');
    }

    // Le rectangle déborde du cercle : on garde seulement ceux qui sont
    // dans le rayon, triés du plus proche au plus loin.
    return NearestHospitalService.sortByDistance(me, hospitals, radius: radius);
  }

  /// Rectangle qui contient le cercle de rayon [radius] autour de [c].
  static _Box _boundingBox(LatLng c, int radius) {
    const metersPerDegree = 111320.0;
    final dLat = radius / metersPerDegree;
    final dLon = radius / (metersPerDegree * math.cos(c.latitude * math.pi / 180));
    return (
      south: c.latitude - dLat,
      west: c.longitude - dLon,
      north: c.latitude + dLat,
      east: c.longitude + dLon,
    );
  }

  /// Interroge tous les serveurs Overpass en parallèle ; renvoie la première
  /// réponse valide, ou échoue si tous ont échoué.
  static Future<List<Hospital>> _fromOverpass(_Box b) {
    // Une recherche par rectangle est bien plus légère que "around".
    final bbox = '(${b.south},${b.west},${b.north},${b.east})';
    final query = '''
[out:json][timeout:25];
(
  nwr["amenity"="hospital"]$bbox;
  nwr["healthcare"="hospital"]$bbox;
);
out center;
''';

    final completer = Completer<List<Hospital>>();
    var failures = 0;

    for (final url in _overpassServers) {
      () async {
        try {
          final r = await http
              .post(
                Uri.parse(url),
                headers: {'User-Agent': _userAgent},
                body: {'data': query},
              )
              .timeout(const Duration(seconds: 30));
          debugPrint('$url → ${r.statusCode}');
          if (r.statusCode != 200) throw Exception('HTTP ${r.statusCode}');

          final data = jsonDecode(utf8.decode(r.bodyBytes));
          final List elements = data['elements'] ?? [];
          final hospitals = elements
              .whereType<Map<String, dynamic>>()
              .map(Hospital.tryFromJson)
              .whereType<Hospital>()
              .toList();
          if (!completer.isCompleted) completer.complete(hospitals);
        } catch (e) {
          debugPrint('$url → ERREUR : $e');
          failures++;
          if (failures == _overpassServers.length && !completer.isCompleted) {
            completer.completeError(Exception('Aucun serveur Overpass disponible'));
          }
        }
      }();
    }

    return completer.future;
  }

  /// Recherche structurée Nominatim (amenity=hospital) dans le rectangle.
  static Future<List<Hospital>> _fromNominatim(_Box b) async {
    final uri = Uri.parse(_nominatimUrl).replace(queryParameters: {
      'amenity': 'hospital',
      'viewbox': '${b.west},${b.north},${b.east},${b.south}',
      'bounded': '1',
      'format': 'jsonv2',
      'limit': '40',
    });

    final r = await http
        .get(uri, headers: {'User-Agent': _userAgent})
        .timeout(const Duration(seconds: 15));
    debugPrint('Nominatim → ${r.statusCode}');
    if (r.statusCode != 200) throw Exception('HTTP ${r.statusCode}');

    final List data = jsonDecode(utf8.decode(r.bodyBytes));
    return data
        .whereType<Map<String, dynamic>>()
        .map(Hospital.tryFromNominatim)
        .whereType<Hospital>()
        .toList();
  }
}
