# Hôpitaux proches

Application Flutter qui affiche sur une carte (OpenStreetMap) les hôpitaux
les plus proches de l'utilisateur, met en avant le plus proche et propose un
bouton **« Y aller »** pour lancer l'itinéraire dans Google Maps ou Waze.

## Prérequis

- [Flutter](https://docs.flutter.dev/get-started/install) **3.47 ou plus récent**
  (Dart 3.13+). Vérifier l'installation avec :
  ```bash
  flutter doctor
  ```
- Pour Android : Android Studio (SDK Android) et un téléphone ou un émulateur.
- Pour iOS : un Mac avec Xcode.
- Une connexion Internet (carte et recherche des hôpitaux) et le GPS activé.

## Lancer l'application

```bash
# 1. Récupérer le projet
git clone https://github.com/mouadaeh/Hopital-Mobile-App.git
cd Hopital-Mobile-App

# 2. Installer les dépendances
flutter pub get

# 3. Voir les appareils disponibles (téléphone branché, émulateur…)
flutter devices

# 4. Lancer l'appli
flutter run                 # sur l'appareil détecté
flutter run -d <id>         # ou sur un appareil précis (id donné par flutter devices)
```

Pendant que l'appli tourne : `r` recharge le code (hot reload), `R` la
redémarre, `q` quitte.

### Sur un téléphone Android

1. Activer les **options pour les développeurs** puis le **débogage USB**.
2. Brancher le téléphone en USB et accepter l'autorisation sur l'écran.
3. `flutter run`

### Sur un émulateur Android

```bash
flutter emulators                      # liste les émulateurs
flutter emulators --launch <id>        # en démarre un
flutter run
```

Sur l'émulateur, la position est fictive : la définir dans
**⋮ (Extended controls) → Location** avant d'ouvrir la carte.

### Au premier lancement

L'appli demande l'autorisation d'accéder à la position : il faut l'accepter,
sinon aucun hôpital ne peut être recherché.

## Générer un APK

```bash
flutter build apk --release
```

Le fichier est créé dans `build/app/outputs/flutter-apk/app-release.apk` et
peut être installé directement sur un téléphone Android.

## Tests

```bash
flutter analyze   # vérification statique du code
flutter test      # tests unitaires et tests d'interface
```

## Structure du code

```
lib/
├── main.dart                          # point d'entrée
├── models/hospital.dart               # modèle Hôpital (+ lecture JSON)
├── screens/
│   ├── welcome_screen.dart            # écran d'accueil
│   └── map_screen.dart                # carte, hôpital le plus proche, « Y aller »
└── services/
    ├── location_service.dart          # position GPS et permissions
    ├── hospital_service.dart          # recherche des hôpitaux (Overpass / Nominatim)
    ├── nearest_hospital_service.dart  # calcul des distances et tri
    └── navigation_service.dart        # ouverture de Google Maps / Waze
```
