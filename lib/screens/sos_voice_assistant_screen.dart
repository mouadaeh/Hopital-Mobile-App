import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:speech_to_text/speech_to_text.dart' as stt;
import 'package:url_launcher/url_launcher.dart';

import '../models/chat_message.dart';
import '../services/ai_assistant_service.dart';
import 'map_screen.dart';
import 'medical_id_screen.dart';

class SosVoiceAssistantScreen extends StatefulWidget {
  const SosVoiceAssistantScreen({super.key});

  @override
  State<SosVoiceAssistantScreen> createState() => _SosVoiceAssistantScreenState();
}

class _SosVoiceAssistantScreenState extends State<SosVoiceAssistantScreen>
    with TickerProviderStateMixin {
  final stt.SpeechToText _speech = stt.SpeechToText();
  final FlutterTts _tts = FlutterTts();
  final AiAssistantService _ai = AiAssistantService();
  final TextEditingController _textController = TextEditingController();
  final ScrollController _scrollController = ScrollController();

  final List<ChatMessage> _messages = [];

  static const _speechIntent = MethodChannel('com.example.hopital_app/speech_intent');

  bool _speechAvailable = false;
  bool _useIntentSpeech = false;
  bool _isListening = false;
  bool _isSpeaking = false;
  bool _isLoading = false;
  bool _emergencyDetected = false;
  String _lastWords = '';
  String _status = '';
  String _localeId = 'fr_FR'; // default French

  late final AnimationController _pulseController;

  static const _locales = <_LocaleOption>[
    _LocaleOption(label: 'Français', localeId: 'fr_FR', ttsLocale: 'fr-FR', short: 'FR'),
    _LocaleOption(label: 'English', localeId: 'en_US', ttsLocale: 'en-US', short: 'EN'),
    _LocaleOption(label: 'العربية', localeId: 'ar_SA', ttsLocale: 'ar-SA', short: 'AR'),
  ];

  @override
  void initState() {
    super.initState();
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
      lowerBound: 0.85,
      upperBound: 1.15,
    )..addStatusListener((status) {
        if (status == AnimationStatus.completed) {
          _pulseController.reverse();
        } else if (status == AnimationStatus.dismissed &&
            (_isListening || _isSpeaking || _isLoading)) {
          _pulseController.forward();
        }
      });
    _initVoice();
    _addAssistantWelcome();
  }

  @override
  void dispose() {
    _pulseController.dispose();
    _speech.stop();
    _tts.stop();
    _textController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _addAssistantWelcome() {
    _messages.add(
      ChatMessage(
        role: 'assistant',
        content:
            "Je suis l'assistant SOS premiers secours. Décrivez la situation. "
            "En cas de danger vital, appelez immédiatement les secours (112 / 15).",
        createdAt: DateTime.now(),
      ),
    );
  }

  Future<void> _initVoice() async {
    try {
      _speechAvailable = await _speech.initialize(
        onStatus: (status) {
          if (!mounted) return;
          final listening = status == 'listening';
          setState(() {
            _isListening = listening;
            _status = listening ? 'Écoute...' : _status == 'Écoute...' ? '' : _status;
          });
          _syncPulse();
        },
        onError: (error) {
          if (!mounted) return;
          setState(() {
            _isListening = false;
            _status = _friendlySpeechError(error.errorMsg);
          });
          _syncPulse();
        },
      );
    } catch (_) {
      _speechAvailable = false;
    }
    // ColorOS/Oppo often disables the RecognitionService needed by
    // speech_to_text; fall back to the system voice-input Activity instead.
    _useIntentSpeech = !_speechAvailable;

    await _configureTts();
    if (mounted) setState(() {});
  }

  Future<void> _configureTts() async {
    await _tts.setSpeechRate(0.45);
    await _tts.setPitch(1.0);
    await _tts.setVolume(1.0);
    await _tts.awaitSpeakCompletion(true);
    await _setTtsLanguage(_localeId);
    _tts.setStartHandler(() {
      if (!mounted) return;
      setState(() => _isSpeaking = true);
      _syncPulse();
    });
    _tts.setCompletionHandler(() {
      if (!mounted) return;
      setState(() => _isSpeaking = false);
      _syncPulse();
    });
    _tts.setErrorHandler((_) {
      if (!mounted) return;
      setState(() => _isSpeaking = false);
      _syncPulse();
    });
  }

  Future<void> _setTtsLanguage(String localeId) async {
    final option = _locales.firstWhere((l) => l.localeId == localeId,
        orElse: () => _locales.first);
    try {
      await _tts.setLanguage(option.ttsLocale);
    } catch (_) {
      // Keep default voice if locale not available.
    }
  }

  void _syncPulse() {
    final active = _isListening || _isSpeaking || _isLoading;
    if (active) {
      if (!_pulseController.isAnimating) _pulseController.forward();
    } else {
      _pulseController.stop();
      _pulseController.value = 1.0;
    }
  }

  String _friendlySpeechError(String code) {
    switch (code) {
      case 'error_permission':
      case 'permission':
        return 'Permission micro refusée. Autorisez le microphone dans les réglages.';
      case 'error_no_match':
        return "Je n'ai pas compris. Réessayez.";
      case 'error_network':
        return 'Erreur réseau de reconnaissance vocale.';
      case 'error_speech_timeout':
        return 'Aucune voix détectée. Réessayez.';
      case 'recognizerNotAvailable':
      case 'error_recognizer_not_available':
        return 'Service de reconnaissance vocale indisponible sur ce téléphone. '
            'Vérifiez la saisie vocale dans les réglages.';
      default:
        return 'Erreur micro: $code';
    }
  }

  Future<void> _toggleListening() async {
    if (_isLoading) return;
    final locale = _locales.firstWhere((l) => l.localeId == _localeId,
        orElse: () => _locales.first);

    if (_isListening) {
      if (_useIntentSpeech) {
        try {
          await _speechIntent.invokeMethod<void>('cancel');
        } catch (_) {}
      } else {
        await _speech.stop();
      }
      if (mounted) setState(() => _isListening = false);
      _syncPulse();
      return;
    }

    if (_isSpeaking) {
      await _tts.stop();
      setState(() => _isSpeaking = false);
    }

    if (!_speechAvailable && !_useIntentSpeech) {
      try {
        _speechAvailable = await _speech.initialize(
          onStatus: (status) {
            if (!mounted) return;
            setState(() => _isListening = status == 'listening');
            _syncPulse();
          },
          onError: (error) {
            if (!mounted) return;
            setState(() {
              _isListening = false;
              _status = _friendlySpeechError(error.errorMsg);
            });
            _syncPulse();
          },
        );
      } catch (_) {
        _speechAvailable = false;
      }
      _useIntentSpeech = !_speechAvailable;
    }

    if (_useIntentSpeech) {
      await _listenWithIntent(locale);
      return;
    }

    setState(() {
      _lastWords = '';
      _status = 'Écoute...';
    });
    _syncPulse();

    try {
      await _speech.listen(
        onResult: (result) {
          if (!mounted) return;
          setState(() {
            _lastWords = result.recognizedWords;
            _textController.text = _lastWords;
            _textController.selection = TextSelection.fromPosition(
              TextPosition(offset: _textController.text.length),
            );
          });
          if (result.finalResult && _lastWords.trim().isNotEmpty) {
            final text = _lastWords.trim();
            _lastWords = '';
            _sendText(text);
          }
        },
        listenOptions: stt.SpeechListenOptions(
          localeId: _localeId,
          listenFor: const Duration(seconds: 30),
          pauseFor: const Duration(seconds: 4),
          partialResults: true,
          cancelOnError: true,
          listenMode: stt.ListenMode.dictation,
        ),
      );
      if (mounted && !_isListening) {
        // onStatus will update; keep UI responsive.
        setState(() => _status = 'Écoute... Parlez maintenant.');
      }
    } catch (e) {
      if (!mounted) return;
      if (e.toString().contains('recognizerNotAvailable')) {
        _speechAvailable = false;
        _useIntentSpeech = true;
        await _listenWithIntent(locale);
        return;
      }
      setState(() {
        _isListening = false;
        _status = 'Micro indisponible: $e';
      });
      _syncPulse();
    }
  }

  /// Uses Android's built-in voice input Activity (ACTION_RECOGNIZE_SPEECH).
  /// Works on devices where the SpeechRecognizer service is unavailable.
  Future<void> _listenWithIntent(_LocaleOption locale) async {
    setState(() {
      _lastWords = '';
      _isListening = true;
      _status = 'Écoute... Parlez maintenant.';
    });
    _syncPulse();

    try {
      final text = await _speechIntent.invokeMethod<String>(
        'start',
        {'locale': locale.localeId},
      );
      if (!mounted) return;
      if (text != null && text.trim().isNotEmpty) {
        final recognized = text.trim();
        setState(() {
          _lastWords = recognized;
          _textController.text = recognized;
          _status = '';
        });
        _sendText(recognized);
      } else {
        setState(() => _status = "Je n'ai pas compris. Réessayez.");
      }
    } on PlatformException catch (e) {
      if (!mounted) return;
      setState(() {
        _status = e.code == 'cancelled' ? '' : _friendlySpeechError(e.code);
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _status = 'Erreur micro: $e');
    } finally {
      if (mounted) {
        setState(() => _isListening = false);
        _syncPulse();
      }
    }
  }

  bool _isLifeThreatening(String text) {
    final t = text.toLowerCase();
    const keywords = <String>[
      // English
      'not breathing', 'no breathing', "can't breathe", 'cannot breathe',
      'choking', 'unconscious', 'unresponsive', 'passed out', 'fainted',
      'heart attack', 'chest pain', 'stroke', 'seizure', 'convulsion',
      'severe bleeding', 'heavy bleeding', 'bleeding a lot',
      'suicide', 'overdose', 'poisoning', 'anaphylaxis', 'allergic shock',
      'drowning', 'electric shock', 'severe burn', 'head injury',
      // French
      'ne respire pas', 'ne respire plus', 'pas de respiration',
      'étouffe', 'etouffe', 'inconscient', 'inconsciente', 'sans réaction',
      'crise cardiaque', 'douleur thoracique', 'avc', 'attaque cérébrale',
      'convulsion', 'saignement abondant', 'saigne beaucoup',
      'suicide', 'surdose', 'empoisonnement', 'choc allergique',
      'noyade', 'électrocution', 'electrocution', 'brûlure grave', 'brulure grave',
      // Arabic
      'لا يتنفس', 'لا تتنفس', 'اختناق', 'فاقد الوعي', 'غائب عن الوعي',
      'نوبة قلبية', 'ألم في الصدر', 'جلطة', 'سكتة دماغية', 'تشنج',
      'نزيف شديد', 'انتحار', 'جرعة زائدة', 'تسمم', 'حساسية شديدة',
      'غرق', 'صدمة كهربائية', 'حروق شديدة',
    ];
    return keywords.any((k) => t.contains(k));
  }

  String _emergencyMessageFor(String localeId) {
    switch (localeId) {
      case 'ar_SA':
        return 'قد تكون حالة طارئة تهدد الحياة. اتصل بخدمات الطوارئ الآن (112). '
            'ابق مع الشخص وحافظ على سلامته حتى وصول المساعدة.';
      case 'en_US':
        return 'This may be a life-threatening emergency. Call emergency services now (112). '
            'Stay with the person and keep them safe until help arrives.';
      case 'fr_FR':
      default:
        return "C'est peut-être une urgence vitale. Appelez immédiatement les secours (112 ou 15). "
            "Restez avec la personne et mettez-la en sécurité en attendant les secours.";
    }
  }

  Future<void> _sendText(String text) async {
    final trimmed = text.trim();
    if (trimmed.isEmpty || _isLoading) return;

    FocusScope.of(context).unfocus();
    _textController.clear();

    final userMsg = ChatMessage(
      role: 'user',
      content: trimmed,
      createdAt: DateTime.now(),
    );

    setState(() {
      _messages.add(userMsg);
      _isLoading = true;
      _status = 'Analyse...';
    });
    _scrollToBottom();
    _syncPulse();

    final emergency = _isLifeThreatening(trimmed);
    if (emergency) {
      final emergencyText = _emergencyMessageFor(_localeId);
      final emergencyMsg = ChatMessage(
        role: 'assistant',
        content: emergencyText,
        createdAt: DateTime.now(),
        isEmergency: true,
      );
      setState(() {
        _emergencyDetected = true;
        _messages.add(emergencyMsg);
      });
      _scrollToBottom();
      // Speak immediately (no AI delay).
      await _speak(emergencyText);
    }

    try {
      final reply = await _ai.send(messages: _messages, locale: _localeId);
      if (!mounted) return;
      setState(() {
        _messages.add(ChatMessage(
          role: 'assistant',
          content: reply,
          createdAt: DateTime.now(),
        ));
        _status = '';
      });
      _scrollToBottom();
      await _speak(reply);
    } catch (e) {
      if (!mounted) return;
      final err = friendlyAiError(e);
      // If we already gave an emergency instruction, don't bury it in errors.
      if (!emergency) {
        setState(() {
          _messages.add(ChatMessage(
            role: 'assistant',
            content: "Erreur: $err",
            createdAt: DateTime.now(),
          ));
          _status = '';
        });
        _scrollToBottom();
      } else {
        setState(() => _status = '');
      }
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
        _syncPulse();
      }
    }
  }

  Future<void> _speak(String text) async {
    if (text.trim().isEmpty) return;
    try {
      await _tts.stop();
      await _setTtsLanguage(_localeId);
      setState(() => _isSpeaking = true);
      _syncPulse();
      await _tts.speak(text);
    } catch (_) {
      if (mounted) {
        setState(() => _isSpeaking = false);
        _syncPulse();
      }
    }
  }

  Future<void> _callEmergency(String number) async {
    final uri = Uri(scheme: 'tel', path: number);
    final ok = await launchUrl(uri);
    if (!ok && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text("Impossible d'ouvrir l'appel ($number).")),
      );
    }
  }

  void _openMap() {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const MapScreen()),
    );
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scrollController.hasClients) return;
      _scrollController.animateTo(
        _scrollController.position.maxScrollExtent + 120,
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOut,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final locale = _locales.firstWhere((l) => l.localeId == _localeId);

    return Scaffold(
      appBar: AppBar(
        title: const Text('SOS Assistant vocal'),
        actions: [
          IconButton(
            icon: const Icon(Icons.badge),
            tooltip: 'Carte médicale',
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const MedicalIdScreen()),
            ),
          ),
          DropdownButtonHideUnderline(
            child: DropdownButton<String>(
              value: _localeId,
              icon: const Icon(Icons.language),
              onChanged: (v) async {
                if (v == null) return;
                setState(() => _localeId = v);
                await _setTtsLanguage(v);
              },
              items: _locales
                  .map((l) => DropdownMenuItem(
                        value: l.localeId,
                        child: Text(l.short),
                      ))
                  .toList(),
            ),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: LayoutBuilder(
        builder: (context, constraints) {
          return Column(
            children: [
              _buildEmergencyBanner(colors),
              Expanded(child: _buildMessages(colors)),
              // Zone basse limitée et défilable : évite tout débordement
              // lorsque le clavier est ouvert ou que le statut est affiché.
              SafeArea(
                top: false,
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxHeight: (constraints.maxHeight * 0.5).clamp(180.0, 420.0),
                  ),
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (_status.isNotEmpty) _buildStatusBar(colors),
                        _buildMicArea(colors, locale),
                        _buildInputBar(colors),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildEmergencyBanner(ColorScheme colors) {
    return Material(
      color: _emergencyDetected ? colors.errorContainer : colors.secondaryContainer,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Row(
          children: [
            Icon(
              Icons.warning_amber_rounded,
              color: _emergencyDetected ? colors.error : colors.secondary,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                _emergencyDetected
                    ? 'Urgence possible : appelez les secours maintenant.'
                    : 'En cas de danger vital, appelez les secours immédiatement.',
                style: TextStyle(
                  color: _emergencyDetected ? colors.onErrorContainer : colors.onSecondaryContainer,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const SizedBox(width: 8),
            FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: colors.error,
                foregroundColor: colors.onError,
                padding: const EdgeInsets.symmetric(horizontal: 10),
              ),
              onPressed: () => _callEmergency('112'),
              icon: const Icon(Icons.call, size: 18),
              label: const Text('112'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMessages(ColorScheme colors) {
    return ListView.builder(
      controller: _scrollController,
      padding: const EdgeInsets.all(12),
      itemCount: _messages.length,
      itemBuilder: (context, index) {
        final msg = _messages[index];
        final isUser = msg.role == 'user';
        final bg = msg.isEmergency
            ? colors.errorContainer
            : isUser
                ? colors.primaryContainer
                : colors.surfaceContainerHighest;
        final fg = msg.isEmergency
            ? colors.onErrorContainer
            : isUser
                ? colors.onPrimaryContainer
                : colors.onSurface;
        return Align(
          alignment: isUser ? Alignment.centerRight : Alignment.centerLeft,
          child: Container(
            margin: const EdgeInsets.symmetric(vertical: 4),
            padding: const EdgeInsets.all(12),
            constraints: BoxConstraints(
              maxWidth: MediaQuery.of(context).size.width * 0.82,
            ),
            decoration: BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (msg.isEmergency)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Text('URGENCE',
                        style: TextStyle(
                            color: colors.error, fontWeight: FontWeight.bold)),
                  ),
                Text(
                  msg.content,
                  style: TextStyle(color: fg, height: 1.35),
                  textDirection: _isArabic(msg.content) ? TextDirection.rtl : TextDirection.ltr,
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  bool _isArabic(String text) {
    return RegExp(r'[\u0600-\u06FF]').hasMatch(text);
  }

  Widget _buildStatusBar(ColorScheme colors) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      color: colors.surfaceContainerLow,
      child: Text(
        _status,
        style: TextStyle(color: colors.primary, fontSize: 13),
      ),
    );
  }

  Widget _buildMicArea(ColorScheme colors, _LocaleOption locale) {
    final active = _isListening || _isSpeaking || _isLoading;
    final label = _isListening
        ? 'Écoute en cours (${locale.label})...'
        : _isSpeaking
            ? "L'assistant parle..."
            : _isLoading
                ? 'Réponse en cours...'
                : 'Appuyez pour parler (${locale.label})';

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
      child: Column(
        children: [
          ScaleTransition(
            scale: active ? _pulseController : const AlwaysStoppedAnimation(1.0),
            child: GestureDetector(
              onTap: _toggleListening,
              child: Container(
                width: 76,
                height: 76,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: _isListening
                      ? colors.error
                      : _isSpeaking
                          ? colors.tertiary
                          : colors.primary,
                  boxShadow: [
                    BoxShadow(
                      color: (_isListening ? colors.error : colors.primary).withValues(alpha: 0.35),
                      blurRadius: active ? 24 : 8,
                      spreadRadius: active ? 4 : 1,
                    ),
                  ],
                ),
                child: Icon(
                  _isListening ? Icons.mic : (_isSpeaking ? Icons.volume_up : Icons.mic_none),
                  color: Colors.white,
                  size: 40,
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text(label, style: TextStyle(color: colors.onSurfaceVariant)),
          if (_isSpeaking)
            TextButton.icon(
              onPressed: () async {
                await _tts.stop();
                if (mounted) setState(() => _isSpeaking = false);
                _syncPulse();
              },
              icon: const Icon(Icons.stop_circle_outlined),
              label: const Text('Arrêter la voix'),
            ),
        ],
      ),
    );
  }

  Widget _buildInputBar(ColorScheme colors) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _textController,
                  minLines: 1,
                  maxLines: 3,
                  textInputAction: TextInputAction.send,
                  onSubmitted: _sendText,
                  decoration: InputDecoration(
                    hintText: 'Décrivez la situation (ou utilisez le micro)...',
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                    isDense: true,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              IconButton.filled(
                onPressed: _isLoading ? null : () => _sendText(_textController.text),
                icon: const Icon(Icons.send),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => _callEmergency('15'),
                  icon: const Icon(Icons.call),
                  label: const Text('Appeler 15'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _openMap,
                  icon: const Icon(Icons.local_hospital),
                  label: const Text('Hôpitaux proches'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            "L'assistant donne des conseils de premiers secours généraux, pas un diagnostic médical.",
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 11, color: colors.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}

class _LocaleOption {
  final String label;
  final String localeId; // speech_to_text
  final String ttsLocale; // flutter_tts
  final String short;
  const _LocaleOption({
    required this.label,
    required this.localeId,
    required this.ttsLocale,
    required this.short,
  });
}