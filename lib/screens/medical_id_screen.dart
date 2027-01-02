import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../models/medical_id.dart';
import '../services/medical_id_storage.dart';

/// Formulaire de création de la carte médicale + affichage du QR code
/// scannable, enregistré localement sur l'appareil.
class MedicalIdScreen extends StatefulWidget {
  const MedicalIdScreen({super.key});

  @override
  State<MedicalIdScreen> createState() => _MedicalIdScreenState();
}

class _MedicalIdScreenState extends State<MedicalIdScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _allergiesController = TextEditingController();
  final _medicationController = TextEditingController();
  final _illnessesController = TextEditingController();

  static const _bloodTypes = <String>[
    'A+',
    'A-',
    'B+',
    'B-',
    'AB+',
    'AB-',
    'O+',
    'O-',
    'Inconnu',
  ];

  String _bloodType = 'Inconnu';
  MedicalId? _medicalId;
  bool _loading = true;
  bool _editing = false;

  @override
  void initState() {
    super.initState();
    _loadSaved();
  }

  @override
  void dispose() {
    _nameController.dispose();
    _allergiesController.dispose();
    _medicationController.dispose();
    _illnessesController.dispose();
    super.dispose();
  }

  Future<void> _loadSaved() async {
    try {
      final saved = await MedicalIdStorage.load();
      if (!mounted) return;
      setState(() {
        _medicalId = saved;
        if (saved != null) _fillForm(saved);
        _loading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _fillForm(MedicalId id) {
    _nameController.text = id.name;
    _bloodType = _bloodTypes.contains(id.bloodType) ? id.bloodType : 'Inconnu';
    _allergiesController.text = id.allergies;
    _medicationController.text = id.medication;
    _illnessesController.text = id.existingIllnesses;
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    final id = MedicalId(
      name: _nameController.text.trim(),
      bloodType: _bloodType,
      allergies: _allergiesController.text.trim(),
      medication: _medicationController.text.trim(),
      existingIllnesses: _illnessesController.text.trim(),
      updatedAt: DateTime.now(),
    );
    try {
      await MedicalIdStorage.save(id);
      if (!mounted) return;
      setState(() {
        _medicalId = id;
        _editing = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Carte médicale enregistrée sur le téléphone.')),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("Impossible d'enregistrer la carte médicale.")),
      );
    }
  }

  Future<void> _delete() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Supprimer la carte médicale ?'),
        content: const Text('Le QR code et les données enregistrées seront supprimés de ce téléphone.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Annuler'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Supprimer'),
          ),
        ],
      ),
    );
    if (confirm != true) return;
    await MedicalIdStorage.clear();
    if (!mounted) return;
    setState(() {
      _medicalId = null;
      _editing = false;
      _nameController.clear();
      _allergiesController.clear();
      _medicationController.clear();
      _illnessesController.clear();
      _bloodType = 'Inconnu';
    });
  }

  @override
  Widget build(BuildContext context) {
    final showQr = _medicalId != null && !_editing;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Carte médicale'),
        actions: [
          if (!_loading && showQr)
            IconButton(
              icon: const Icon(Icons.edit),
              tooltip: 'Modifier',
              onPressed: () => setState(() => _editing = true),
            ),
          if (!_loading && showQr)
            IconButton(
              icon: const Icon(Icons.delete_outline),
              tooltip: 'Supprimer',
              onPressed: _delete,
            ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : showQr
              ? _buildQrView(_medicalId!)
              : _buildForm(),
    );
  }

  Widget _buildQrView(MedicalId id) {
    final colors = Theme.of(context).colorScheme;
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              children: [
                Icon(Icons.badge, size: 40, color: colors.primary),
                const SizedBox(height: 8),
                Text(
                  'Carte médicale de ${id.name}',
                  style: Theme.of(context).textTheme.titleLarge,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 4),
                Text(
                  'À présenter aux secours en cas d\'urgence',
                  style: TextStyle(color: colors.onSurfaceVariant),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 20),
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: colors.outlineVariant),
                  ),
                  child: QrImageView(
                    data: id.toQrPayload(),
                    version: QrVersions.auto,
                    size: 240,
                    backgroundColor: Colors.white,
                    errorCorrectionLevel: QrErrorCorrectLevel.M,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'Scannez ce QR code pour lire les informations médicales.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 13, color: colors.onSurfaceVariant),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _infoRow('Nom', id.name),
                _infoRow('Groupe sanguin', id.bloodType),
                _infoRow('Allergies', id.allergies),
                _infoRow('Médicaments', id.medication),
                _infoRow('Maladies existantes', id.existingIllnesses),
                const Divider(height: 24),
                Text(
                  'Enregistré sur cet appareil le ${_formatDate(id.updatedAt)}.',
                  style: TextStyle(fontSize: 12, color: colors.onSurfaceVariant),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        FilledButton.icon(
          onPressed: () => setState(() => _editing = true),
          icon: const Icon(Icons.edit),
          label: const Text('Modifier les informations'),
        ),
      ],
    );
  }

  Widget _infoRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 130,
            child: Text(label, style: const TextStyle(fontWeight: FontWeight.w600)),
          ),
          Expanded(
            child: Text(value.trim().isEmpty ? 'Aucun' : value),
          ),
        ],
      ),
    );
  }

  String _formatDate(DateTime date) {
    final d = '${date.day.toString().padLeft(2, '0')}/${date.month.toString().padLeft(2, '0')}/${date.year}';
    final t = '${date.hour.toString().padLeft(2, '0')}:${date.minute.toString().padLeft(2, '0')}';
    return '$d à $t';
  }

  Widget _buildForm() {
    return Form(
      key: _formKey,
      child: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Text(
            'Créez votre carte médicale',
            style: Theme.of(context).textTheme.headlineSmall,
          ),
          const SizedBox(height: 8),
          const Text(
            'Ces informations seront transformées en QR code à montrer aux secours et sauvegardées sur ce téléphone.',
          ),
          const SizedBox(height: 20),
          TextFormField(
            controller: _nameController,
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(
              labelText: 'Nom complet *',
              prefixIcon: Icon(Icons.person),
              border: OutlineInputBorder(),
            ),
            validator: (v) => (v == null || v.trim().isEmpty)
                ? 'Veuillez saisir votre nom'
                : null,
          ),
          const SizedBox(height: 16),
          DropdownButtonFormField<String>(
            initialValue: _bloodType,
            decoration: const InputDecoration(
              labelText: 'Groupe sanguin',
              prefixIcon: Icon(Icons.bloodtype),
              border: OutlineInputBorder(),
            ),
            items: _bloodTypes
                .map((b) => DropdownMenuItem(value: b, child: Text(b)))
                .toList(),
            onChanged: (v) => setState(() => _bloodType = v ?? 'Inconnu'),
          ),
          const SizedBox(height: 16),
          TextFormField(
            controller: _allergiesController,
            maxLines: 2,
            decoration: const InputDecoration(
              labelText: 'Allergies',
              hintText: 'Ex: pénicilline, arachides…',
              prefixIcon: Icon(Icons.warning_amber_rounded),
              border: OutlineInputBorder(),
              alignLabelWithHint: true,
            ),
          ),
          const SizedBox(height: 16),
          TextFormField(
            controller: _medicationController,
            maxLines: 2,
            decoration: const InputDecoration(
              labelText: 'Médicaments',
              hintText: 'Ex: insuline, aspirine…',
              prefixIcon: Icon(Icons.medication),
              border: OutlineInputBorder(),
              alignLabelWithHint: true,
            ),
          ),
          const SizedBox(height: 16),
          TextFormField(
            controller: _illnessesController,
            maxLines: 3,
            decoration: const InputDecoration(
              labelText: 'Maladies existantes',
              hintText: 'Ex: diabète, asthme, hypertension…',
              prefixIcon: Icon(Icons.monitor_heart),
              border: OutlineInputBorder(),
              alignLabelWithHint: true,
            ),
          ),
          const SizedBox(height: 24),
          SizedBox(
            width: double.infinity,
            height: 52,
            child: FilledButton.icon(
              onPressed: _submit,
              icon: const Icon(Icons.qr_code_2),
              label: const Text('Générer le QR code'),
            ),
          ),
          if (_medicalId != null) ...[
            const SizedBox(height: 8),
            TextButton(
              onPressed: () => setState(() => _editing = false),
              child: const Text('Annuler et voir mon QR code'),
            ),
          ],
        ],
      ),
    );
  }
}
