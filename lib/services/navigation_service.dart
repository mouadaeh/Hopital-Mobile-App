import 'package:latlong2/latlong.dart';
import 'package:url_launcher/url_launcher.dart';

/// Applications de navigation proposées par le bouton « Y aller ».
enum NavApp {
  googleMaps('Google Maps'),
  waze('Waze');

  const NavApp(this.label);
  final String label;
}

/// Ouvre un itinéraire vers une destination dans une appli de navigation.
class NavigationService {
  /// Lien universel : ouvre l'appli si elle est installée, sinon le site web.
  static Uri uriFor(NavApp app, LatLng dest) {
    final ll = '${dest.latitude},${dest.longitude}';
    return switch (app) {
      NavApp.googleMaps => Uri.parse(
          'https://www.google.com/maps/dir/?api=1&destination=$ll&travelmode=driving'),
      NavApp.waze => Uri.parse('https://waze.com/ul?ll=$ll&navigate=yes'),
    };
  }

  /// Renvoie `false` si aucune appli (ni navigateur) n'a pu ouvrir le lien.
  static Future<bool> open(NavApp app, LatLng dest) async {
    try {
      return await launchUrl(
        uriFor(app, dest),
        mode: LaunchMode.externalApplication,
      );
    } catch (_) {
      return false;
    }
  }
}
