import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

import 'package:hopital_app/models/hospital.dart';
import 'package:hopital_app/screens/map_screen.dart';
import 'package:hopital_app/services/navigation_service.dart';
import 'package:hopital_app/services/nearest_hospital_service.dart';

void main() {
  group('Hospital.tryFromJson', () {
    test('lit un node (lat/lon directs)', () {
      final h = Hospital.tryFromJson({
        'type': 'node',
        'lat': 31.63,
        'lon': -8.0,
        'tags': {'name': 'CHU Mohammed VI'},
      })!;
      expect(h.name, 'CHU Mohammed VI');
      expect(h.position, const LatLng(31.63, -8.0));
    });

    test('lit un way via son center', () {
      final h = Hospital.tryFromJson({
        'type': 'way',
        'center': {'lat': 31, 'lon': -8},
        'tags': {'name': 'Hôpital Ibn Tofail'},
      })!;
      expect(h.position, const LatLng(31, -8));
    });

    test('nom par défaut si absent', () {
      final h = Hospital.tryFromJson({'lat': 1.0, 'lon': 2.0})!;
      expect(h.name, 'Hôpital sans nom');
    });

    test('renvoie null sans coordonnées', () {
      expect(Hospital.tryFromJson({'type': 'way', 'tags': {}}), isNull);
    });
  });

  group('Hospital.tryFromNominatim', () {
    test('lit un résultat jsonv2 (lat/lon en texte)', () {
      final h = Hospital.tryFromNominatim({
        'lat': '48.8375846',
        'lon': '2.3652545',
        'name': 'Hôpital Pitié-Salpêtrière',
      })!;
      expect(h.name, 'Hôpital Pitié-Salpêtrière');
      expect(h.position, const LatLng(48.8375846, 2.3652545));
    });

    test('nom par défaut si vide', () {
      final h = Hospital.tryFromNominatim({'lat': '1', 'lon': '2', 'name': ''})!;
      expect(h.name, 'Hôpital sans nom');
    });

    test('renvoie null si coordonnées invalides', () {
      expect(Hospital.tryFromNominatim({'lat': 'x', 'lon': '2'}), isNull);
    });
  });

  test('NearestHospitalService.sortByDistance trie et filtre par rayon', () {
    const me = LatLng(31.63, -8.0);
    final loin = Hospital(name: 'Loin', position: const LatLng(31.66, -8.0)); // ~3.3 km
    final proche = Hospital(name: 'Proche', position: const LatLng(31.635, -8.0)); // ~550 m
    final horsRayon = Hospital(name: 'Hors rayon', position: const LatLng(32.0, -8.0)); // ~41 km

    final result = NearestHospitalService.sortByDistance(
      me,
      [loin, horsRayon, proche],
      radius: 10000,
    );

    expect(result.map((h) => h.name), ['Proche', 'Loin']);
    expect(result.first.distance, closeTo(556, 5));
  });

  test('formatDistance', () {
    expect(formatDistance(850), '850 m');
    expect(formatDistance(2340), '2.3 km');
  });

  group('NavigationService.uriFor', () {
    const dest = LatLng(31.63, -8.0);

    test('Google Maps : itinéraire en voiture vers la destination', () {
      final uri = NavigationService.uriFor(NavApp.googleMaps, dest);
      expect(uri.host, 'www.google.com');
      expect(uri.path, '/maps/dir/');
      expect(uri.queryParameters['destination'], '31.63,-8.0');
      expect(uri.queryParameters['travelmode'], 'driving');
    });

    test('Waze : navigation directe vers la destination', () {
      final uri = NavigationService.uriFor(NavApp.waze, dest);
      expect(uri.host, 'waze.com');
      expect(uri.queryParameters['ll'], '31.63,-8.0');
      expect(uri.queryParameters['navigate'], 'yes');
    });
  });

  group('MapScreen', () {
    final hopital = Hospital(
      name: 'CHU Mohammed VI',
      position: const LatLng(31.635, -8.0),
      distance: 550,
    );
    Future<MapData> loader() async =>
        (position: const LatLng(31.63, -8.0), hospitals: [hopital]);

    testWidgets('« Y aller » ouvre l\'appli choisie vers l\'hôpital', (tester) async {
      NavApp? app;
      LatLng? dest;
      await tester.pumpWidget(MaterialApp(
        home: MapScreen(
          loader: loader,
          openRoute: (a, d) async {
            app = a;
            dest = d;
            return true;
          },
        ),
      ));
      await tester.pump();

      await tester.tap(find.text('Y aller'));
      await tester.pumpAndSettle();
      expect(find.text('Google Maps'), findsOneWidget);
      expect(find.text('Waze'), findsOneWidget);

      await tester.tap(find.text('Waze'));
      await tester.pumpAndSettle();
      expect(app, NavApp.waze);
      expect(dest, hopital.position);
    });

    testWidgets('« Y aller » signale un échec d\'ouverture', (tester) async {
      await tester.pumpWidget(MaterialApp(
        home: MapScreen(loader: loader, openRoute: (_, _) async => false),
      ));
      await tester.pump();

      await tester.tap(find.text('Y aller'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Google Maps'));
      await tester.pumpAndSettle();
      expect(find.text('Impossible d\'ouvrir Google Maps'), findsOneWidget);
    });

    testWidgets('affiche un indicateur pendant le chargement', (tester) async {
      final completer = Completer<MapData>();
      await tester.pumpWidget(
        MaterialApp(home: MapScreen(loader: () => completer.future)),
      );
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
    });

    testWidgets('affiche l\'erreur puis réessaie', (tester) async {
      var calls = 0;
      Future<MapData> loader() async {
        calls++;
        throw Exception('Active le GPS du téléphone');
      }

      await tester.pumpWidget(MaterialApp(home: MapScreen(loader: loader)));
      await tester.pump();

      // Le préfixe "Exception: " ne doit pas apparaître.
      expect(find.text('Active le GPS du téléphone'), findsOneWidget);
      expect(find.text('Réessayer'), findsOneWidget);

      await tester.tap(find.text('Réessayer'));
      await tester.pump();
      expect(calls, 2);
    });
  });
}
