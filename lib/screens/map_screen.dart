import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../models/hospital.dart';
import '../services/hospital_service.dart';
import '../services/location_service.dart';
import '../services/navigation_service.dart';
import 'medical_id_screen.dart';
import 'sos_hospital_popup.dart';
import 'sos_voice_assistant_screen.dart';

/// Données affichées par l'écran : ma position et les hôpitaux triés.
typedef MapData = ({LatLng position, List<Hospital> hospitals});

/// Fonction qui charge les données (remplaçable dans les tests).
typedef MapDataLoader = Future<MapData> Function();

Future<MapData> _defaultLoader() async {
  final pos = await LocationService.getCurrentPosition();
  final me = LatLng(pos.latitude, pos.longitude);
  final hospitals = await HospitalService.getNearby(me);
  return (position: me, hospitals: hospitals);
}

/// Fonction qui ouvre l'itinéraire (remplaçable dans les tests).
typedef RouteOpener = Future<bool> Function(NavApp app, LatLng dest);

/// 850 → "850 m", 2340 → "2.3 km".
String formatDistance(double meters) => meters < 1000
    ? '${meters.round()} m'
    : '${(meters / 1000).toStringAsFixed(1)} km';

class MapScreen extends StatefulWidget {
  const MapScreen({
    super.key,
    this.loader = _defaultLoader,
    this.openRoute = NavigationService.open,
  });

  final MapDataLoader loader;
  final RouteOpener openRoute;

  @override
  State<MapScreen> createState() => _MapScreenState();
}

class _MapScreenState extends State<MapScreen> {
  LatLng? _position;
  List<Hospital> _hospitals = [];
  Hospital? _selected; // hôpital touché sur la carte
  String? _error;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  Future<void> _loadData() async {
    try {
      final data = await widget.loader();
      if (!mounted) return; // l'écran a été fermé pendant le chargement
      setState(() {
        _position = data.position;
        _hospitals = data.hospitals;
        _selected = null;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString().replaceFirst('Exception: ', '');
        _loading = false;
      });
    }
  }

  void _reload() {
    setState(() {
      _error = null;
      _loading = true;
    });
    _loadData();
  }

  /// Demande quelle appli utiliser, puis ouvre l'itinéraire vers [h].
  Future<void> _goTo(Hospital h) async {
    final app = await showModalBottomSheet<NavApp>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              title: Text('Itinéraire vers ${h.name}'),
              subtitle: const Text('Ouvrir avec…'),
            ),
            for (final app in NavApp.values)
              ListTile(
                leading: const Icon(Icons.navigation),
                title: Text(app.label),
                onTap: () => Navigator.pop(context, app),
              ),
          ],
        ),
      ),
    );
    if (app == null) return; // feuille fermée sans choix

    final ok = await widget.openRoute(app, h.position);
    if (!ok && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text("Impossible d'ouvrir ${app.label}")),
      );
    }
  }

  /// Au clic sur SOS : ouvre l'assistant vocal ET affiche la notification
  /// avec l'hôpital le plus proche au-dessus de l'écran.
  void _onSosPressed() {
    final nearest = _hospitals.isNotEmpty ? _hospitals.first : null;
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const SosVoiceAssistantScreen()),
    );
    showDialog<void>(
      context: context,
      barrierDismissible: true,
      builder: (_) => SosHospitalPopup(
        initialHospital: nearest,
        loader: () async {
          final data = await widget.loader();
          return (position: data.position, hospitals: data.hospitals);
        },
      ),
    );
  }

  void _openMedicalId() {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const MedicalIdScreen()),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Hôpitaux proches'),
        actions: [
          IconButton(
            icon: const Icon(Icons.badge),
            tooltip: 'Carte médicale',
            onPressed: _openMedicalId,
          ),
          IconButton(
            icon: const Icon(Icons.sos, color: Colors.red),
            tooltip: 'SOS Vocal',
            onPressed: _onSosPressed,
          ),
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: 'Actualiser',
            onPressed: _loading ? null : _reload,
          ),
        ],
      ),
      body: _buildBody(),
    );
  }

  Widget _buildBody() {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }

    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(_error!, textAlign: TextAlign.center),
              const SizedBox(height: 12),
              ElevatedButton(onPressed: _reload, child: const Text('Réessayer')),
            ],
          ),
        ),
      );
    }

    final nearest = _hospitals.isNotEmpty ? _hospitals.first : null;
    final shown = _selected ?? nearest;

    return Stack(
      children: [
        FlutterMap(
          options: MapOptions(
            initialCenter: _position!,
            initialZoom: 13,
            // Toucher la carte (hors marqueur) revient au plus proche.
            onTap: (_, _) => setState(() => _selected = null),
          ),
          children: [
            TileLayer(
              urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
              userAgentPackageName: 'com.example.hopital_app',
            ),
            MarkerLayer(
              markers: [
                // Hôpitaux : vert pour le plus proche, rouge pour les autres
                for (final h in _hospitals)
                  Marker(
                    point: h.position,
                    width: 40,
                    height: 40,
                    child: GestureDetector(
                      onTap: () => setState(() => _selected = h),
                      child: Icon(
                        Icons.local_hospital,
                        color: h == nearest ? Colors.green : Colors.red,
                        size: h == nearest || h == _selected ? 40 : 30,
                      ),
                    ),
                  ),
                // Moi
                Marker(
                  point: _position!,
                  width: 40,
                  height: 40,
                  child: const Icon(
                    Icons.person_pin_circle,
                    color: Colors.blue,
                    size: 40,
                  ),
                ),
              ],
            ),
          ],
        ),
        // Carte d'info en bas
        Positioned(
          left: 16,
          right: 16,
          bottom: 24,
          child: Card(
            child: ListTile(
              leading: Icon(
                Icons.local_hospital,
                color: shown == nearest ? Colors.green : Colors.red,
              ),
              title: Text(shown?.name ?? 'Aucun hôpital trouvé à 10 km'),
              subtitle: shown == null
                  ? null
                  : Text(
                      shown == nearest
                          ? 'Le plus proche : ${formatDistance(shown.distance)}'
                          : 'À ${formatDistance(shown.distance)}',
                    ),
              trailing: shown == null
                  ? null
                  : FilledButton.icon(
                      onPressed: () => _goTo(shown),
                      icon: const Icon(Icons.directions),
                      label: const Text('Y aller'),
                    ),
            ),
          ),
        ),
      ],
    );
  }
}
