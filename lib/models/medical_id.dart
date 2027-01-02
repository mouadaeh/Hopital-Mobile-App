/// Informations médicales saisies par l'utilisateur pour sa carte d'identité
/// médicale (encodées ensuite dans un QR code).
class MedicalId {
  final String name;
  final String bloodType;
  final String allergies;
  final String medication;
  final String existingIllnesses;
  final DateTime updatedAt;

  const MedicalId({
    required this.name,
    required this.bloodType,
    required this.allergies,
    required this.medication,
    required this.existingIllnesses,
    required this.updatedAt,
  });

  Map<String, dynamic> toJson() => {
        'name': name,
        'bloodType': bloodType,
        'allergies': allergies,
        'medication': medication,
        'existingIllnesses': existingIllnesses,
        'updatedAt': updatedAt.toIso8601String(),
      };

  factory MedicalId.fromJson(Map<String, dynamic> json) => MedicalId(
        name: (json['name'] as String?) ?? '',
        bloodType: (json['bloodType'] as String?) ?? '',
        allergies: (json['allergies'] as String?) ?? '',
        medication: (json['medication'] as String?) ?? '',
        existingIllnesses: (json['existingIllnesses'] as String?) ?? '',
        updatedAt: DateTime.tryParse((json['updatedAt'] as String?) ?? '') ??
            DateTime.now(),
      );

  /// Texte lisible lors du scan du QR code.
  String toQrPayload() {
    String line(String label, String value) =>
        '$label: ${value.trim().isEmpty ? "Aucun" : value.trim()}';
    return [
      'CARTE MEDICALE / MEDICAL ID',
      line('Nom', name),
      line('Groupe sanguin', bloodType),
      line('Allergies', allergies),
      line('Medicaments', medication),
      line('Maladies existantes', existingIllnesses),
    ].join('\n');
  }
}
