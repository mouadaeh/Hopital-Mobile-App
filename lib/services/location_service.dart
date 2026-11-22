import 'dart:async';

import 'package:geolocator/geolocator.dart';

class LocationService {
  /// Renvoie la position actuelle, ou lance une erreur avec un message clair.
  static Future<Position> getCurrentPosition() async {
    if (!await Geolocator.isLocationServiceEnabled()) {
      throw Exception('Active le GPS du téléphone');
    }

    LocationPermission permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    if (permission == LocationPermission.deniedForever) {
      throw Exception(
        'Permission de localisation refusée définitivement.\n'
        'Autorise-la dans les réglages du téléphone.',
      );
    }
    if (permission == LocationPermission.denied) {
      throw Exception('Permission de localisation refusée');
    }

    try {
      return await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 15),
        ),
      );
    } on TimeoutException {
      // Pas de signal GPS (en intérieur…) : on se rabat sur la dernière position connue.
      Position? last;
      try {
        last = await Geolocator.getLastKnownPosition();
      } catch (_) {
        // Non supporté sur certaines plateformes (web).
      }
      if (last != null) return last;
      throw Exception('Position introuvable, réessaie à l\'extérieur');
    }
  }
}
