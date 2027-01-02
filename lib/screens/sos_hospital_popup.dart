import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';

import '../models/hospital.dart';
import '../services/hospital_service.dart';
import '../services/location_service.dart';
import '../services/navigation_service.dart';

typedef SosNearestLoader =
    Future<({LatLng position, List<Hospital> hospitals})> Function();

Future<({LatLng position, List<Hospital> hospitals})> _defaultSosLoader() async {
  final pos = await LocationService.getCurrentPosition();
  final me = LatLng(pos.latitude, pos.longitude);
  final hospitals = await HospitalService.getNearby(me);
  return (position: me, hospitals: hospitals);
}

/// Notification affichée au clic sur SOS : hôpital le plus proche,
/// bouton « Y aller » (Google Maps) et bouton de fermeture en haut.
class SosHospitalPopup extends StatefulWidget {
  const SosHospitalPopup({
    super.key,
    this.initialHospital,
    this.loader = _defaultSosLoader,
  });

  final Hospital? initialHospital;
  final SosNearestLoader loader;

  @override
  State<SosHospitalPopup> createState() => _SosHospitalPopupState();
}

class _SosHospitalPopupState extends State<SosHospitalPopup> {
  Hospital? _hospital;
  bool _loading = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _hospital = widget.initialHospital;
    // On rafraîchit la position et l'hôpital le plus proche en arrière-plan.
    _refresh(showSpinner: _hospital == null);
  }

  Future<void> _refresh({bool showSpinner = true}) async {
    if (showSpinner && mounted) setState(() => _loading = true);
    try {
      final data = await widget.loader();
      if (!mounted) return;
      setState(() {
        _hospital = data.hospitals.isNotEmpty ? data.hospitals.first : _hospital;
        _error = _hospital == null ? 'Aucun hôpital trouvé à proximité.' : null;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = _hospital == null
            ? e.toString().replaceFirst('Exception: ', '')
            : null;
        _loading = false;
      });
    }
  }

  Future<void> _goToGoogleMaps(Hospital hospital) async {
    final ok = await NavigationService.open(NavApp.googleMaps, hospital.position);
    if (!ok && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("Impossible d'ouvrir Google Maps.")),
      );
    }
  }

  static String _formatDistance(double meters) => meters < 1000
      ? '${meters.round()} m'
      : '${(meters / 1000).toStringAsFixed(1)} km';

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final hospital = _hospital;

    return Dialog(
      alignment: Alignment.topCenter,
      insetPadding: const EdgeInsets.fromLTRB(16, 56, 16, 16),
      backgroundColor: Colors.transparent,
      child: Container(
        decoration: BoxDecoration(
          color: colors.surface,
          borderRadius: BorderRadius.circular(20),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.22),
              blurRadius: 20,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Barre supérieure avec bouton de fermeture
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 8, 10),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: colors.errorContainer,
                      shape: BoxShape.circle,
                    ),
                    child: Icon(Icons.sos, color: colors.error, size: 22),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'SOS — Hôpital le plus proche',
                          style: Theme.of(context).textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.bold,
                              ),
                        ),
                        Text(
                          'En cas d\'urgence vitale, appelez le 112 / 15',
                          style: TextStyle(
                              fontSize: 12, color: colors.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close),
                    tooltip: 'Fermer',
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.all(16),
              child: _buildContent(colors, hospital),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildContent(ColorScheme colors, Hospital? hospital) {
    if (_loading && hospital == null) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 20),
        child: Center(child: CircularProgressIndicator()),
      );
    }

    if (hospital == null) {
      return Column(
        children: [
          Text(
            _error ?? 'Recherche de l\'hôpital le plus proche...',
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: () => _refresh(),
            icon: const Icon(Icons.refresh),
            label: const Text('Réessayer'),
          ),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(Icons.local_hospital, color: colors.error, size: 28),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                hospital.name,
                style: const TextStyle(
                    fontSize: 16, fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Padding(
          padding: const EdgeInsets.only(left: 38),
          child: Text(
            'Distance : ${_formatDistance(hospital.distance)}',
            style: TextStyle(color: colors.onSurfaceVariant),
          ),
        ),
        const SizedBox(height: 16),
        SizedBox(
          width: double.infinity,
          child: FilledButton.icon(
            onPressed: () => _goToGoogleMaps(hospital),
            icon: const Icon(Icons.directions),
            label: const Text('Y aller (Google Maps)'),
          ),
        ),
      ],
    );
  }
}
