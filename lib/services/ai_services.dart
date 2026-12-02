import 'dart:convert';
import 'dart:typed_data';
import 'package:http/http.dart' as http;
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'dart:async';
import 'dart:math';

/// AI Service für Conversational Chat + Rezepte mit robustem Fallback-System
class AiService {
  AiService({
    String? apiKey,
    String? baseUrl,
    String? visionModel,
    String? textModel,
  })  : _apiKey = apiKey ?? _getApiKey(),
        _baseUrl = baseUrl ?? _getBaseUrl(),
        _visionModel = visionModel ?? _getVisionModel(),
        _textModel = textModel ?? _getTextModel();

  final String _apiKey;
  final String _baseUrl;
  final String _visionModel;
  final String _textModel;

  // ---------------------- Modelle ----------------------
  static const List<String> _freeTextModels = [
    'deepseek/deepseek-v3.2',
  ];

  static const List<String> _freeVisionModels = [
    'google/gemini-2.5-flash-lite',
  ];

  // ---------------------- Status ----------------------
  final StreamController<String> _statusController = StreamController.broadcast();
  Stream<String> get statusStream => _statusController.stream;

  // ---------------------- ENV HELPERS ----------------------
  static String _getApiKey() {
    try {
      final fromEnv = dotenv.env['OPENROUTER_API_KEY'];
      if (fromEnv != null && fromEnv.isNotEmpty) return fromEnv;
    } catch (_) {}
    final fromDartDefine = const String.fromEnvironment('OPENROUTER_API_KEY');
    if (fromDartDefine.isNotEmpty) return fromDartDefine;
    return 'YOUR_FALLBACK_KEY_HERE';
  }

  static String _getBaseUrl() {
    try {
      final fromEnv = dotenv.env['OPENROUTER_BASE_URL'];
      if (fromEnv != null && fromEnv.isNotEmpty) return fromEnv;
    } catch (_) {}
    return const String.fromEnvironment(
      'OPENROUTER_BASE_URL',
      defaultValue: 'https://openrouter.ai/api/v1',
    );
  }

  static String _getVisionModel() {
    try {
      final fromEnv = dotenv.env['OPENROUTER_VISION_MODEL'];
      if (fromEnv != null && fromEnv.isNotEmpty) return fromEnv;
    } catch (_) {}
    return const String.fromEnvironment(
      'OPENROUTER_VISION_MODEL',
      defaultValue: 'google/gemini-flash-1.5',
    );
  }

  static String _getTextModel() {
    try {
      final fromEnv = dotenv.env['TEXT_MODEL'];
      if (fromEnv != null && fromEnv.isNotEmpty) return fromEnv;
    } catch (_) {}
    return const String.fromEnvironment(
      'TEXT_MODEL',
      defaultValue: 'deepseek/deepseek-chat-v3-0324:free',
    );
  }

  bool get hasVision => _visionModel.isNotEmpty && _apiKey.isNotEmpty && _apiKey != 'YOUR_FALLBACK_KEY_HERE';
  bool get hasTextGeneration => _textModel.isNotEmpty && _apiKey.isNotEmpty && _apiKey != 'YOUR_FALLBACK_KEY_HERE';

  // ---------------------- Robust API Call ----------------------
  Future<String?> _makeRobustApiCall({
    required List<Map<String, dynamic>> messages,
    required List<String> modelsToTry,
    double temperature = 0.8,
    int maxTokens = 1000,
    String taskDescription = 'API-Aufruf',
    int maxRetriesPerModel = 4,
  }) async {
    if (_apiKey.isEmpty || _apiKey == 'YOUR_FALLBACK_KEY_HERE') {
      _statusController.add('❌ Keine gültige API-Konfiguration verfügbar');
      return null;
    }

    int totalAttempts = 0;
    final maxTotalAttempts = modelsToTry.length * maxRetriesPerModel;

    for (int modelIndex = 0; modelIndex < modelsToTry.length; modelIndex++) {
      final model = modelsToTry[modelIndex];
      final modelName = model.split('/').last.split(':').first;
      _statusController.add('🔄 Verwende Modell: $modelName (${modelIndex + 1}/${modelsToTry.length})');

      for (int attempt = 0; attempt < maxRetriesPerModel; attempt++) {
        totalAttempts++;
        _statusController.add('⏳ $taskDescription - Versuch $totalAttempts/$maxTotalAttempts mit $modelName');

        try {
          final requestBody = {
            'model': model,
            'messages': messages,
            'temperature': temperature,
            'max_tokens': maxTokens,
          };

          print('Making request to model: $model');
          print('Request body: ${jsonEncode(requestBody)}');

          final response = await http.post(
            Uri.parse('$_baseUrl/chat/completions'),
            headers: {
              'Authorization': 'Bearer $_apiKey',
              'Content-Type': 'application/json',
              'HTTP-Referer': 'https://chefmate.app',
              'X-Title': 'ChefMate App',
            },
            body: jsonEncode(requestBody),
          ).timeout(
            Duration(seconds: 45 + (attempt * 15)),
            onTimeout: () => throw TimeoutException('Request timeout after ${45 + (attempt * 15)}s'),
          );

          print('Response status: ${response.statusCode}');
          print('Response body: ${response.body}');

          if (response.statusCode == 200) {
            try {
              final body = jsonDecode(response.body) as Map<String, dynamic>;
              final content = body['choices']?[0]?['message']?['content'] as String?;
              
              if (content != null && content.trim().isNotEmpty) {
                _statusController.add('✅ Erfolgreich mit $modelName');
                return content;
              } else {
                _statusController.add('⚠️ Leere Antwort von $modelName');
              }
            } catch (e) {
              _statusController.add('⚠️ JSON Parse Error: ${e.toString()}');
            }
          } else if (response.statusCode == 429) {
            _statusController.add('⚠️ Rate limit erreicht für $modelName - warte ${5 + attempt * 3}s');
            await Future.delayed(Duration(seconds: 5 + attempt * 3));
          } else if (response.statusCode >= 400 && response.statusCode < 500) {
            _statusController.add('⚠️ Client Error (${response.statusCode}) für $modelName: ${response.body}');
            // Don't retry client errors for this model, but continue to next attempt for robustness
            if (attempt == maxRetriesPerModel - 1) break;
          } else {
            _statusController.add('⚠️ Server Error (${response.statusCode}) für $modelName');
          }
        } catch (e) {
          final errorMsg = e.toString();
          if (errorMsg.contains('TimeoutException')) {
            _statusController.add('⏰ Timeout für $modelName (Versuch ${attempt + 1})');
          } else if (errorMsg.contains('SocketException')) {
            _statusController.add('🌐 Netzwerk-Fehler für $modelName');
          } else {
            _statusController.add('⚠️ Fehler für $modelName: ${errorMsg.length > 60 ? errorMsg.substring(0, 60) + "..." : errorMsg}');
          }
        }

        if (attempt < maxRetriesPerModel - 1) {
          final delay = Duration(milliseconds: (800 * pow(1.5, attempt)).round() + Random().nextInt(1500));
          _statusController.add('⏸️ Warte ${delay.inMilliseconds}ms vor nächstem Versuch...');
          await Future.delayed(delay);
        }
      }
      _statusController.add('❌ Modell $modelName nach $maxRetriesPerModel Versuchen fehlgeschlagen');
    }

    _statusController.add('❌ Alle ${modelsToTry.length} Modelle fehlgeschlagen ($totalAttempts Versuche)');
    return null;
  }

  // ---------------------- Chat ----------------------
  Future<String> getChatResponse(String message, List<Map<String, String>> history) async {
    final messages = <Map<String, dynamic>>[
      {'role': 'system', 'content': 'Du bist ein freundlicher, erfahrener Koch. Antworte wie in einem echten Gespräch auf Deutsch.'}
    ];

    final recent = history.length > 10 ? history.sublist(history.length - 10) : history;
    for (final msg in recent) {
      messages.add({'role': msg['role'] ?? 'user', 'content': msg['content'] ?? ''});
    }
    messages.add({'role': 'user', 'content': message});

    final result = await _makeRobustApiCall(
      messages: messages,
      modelsToTry: _freeTextModels,
      temperature: 0.8,
      maxTokens: 1000,
      taskDescription: 'Chat-Antwort',
      maxRetriesPerModel: 4,
    );
    return result ?? _getChatFallback(message);
  }

  Future<String> getChatResponseRestricted(String message, List<Map<String, String>> history) async {
    if (!_isCookingRelated(message)) {
      return _getNonCookingResponse(message);
    }

    final messages = <Map<String, dynamic>>[
      {'role': 'system', 'content': 'Du bist ein spezialisierter Kochassistent. Antworte nur zu Kochen, Rezepten, Zutaten und kulinarischen Themen auf Deutsch. Sei hilfreich und detailliert.'}
    ];

    final recent = history.length > 8 ? history.sublist(history.length - 8) : history;
    for (final msg in recent) {
      messages.add({'role': msg['role'] ?? 'user', 'content': msg['content'] ?? ''});
    }
    messages.add({'role': 'user', 'content': message});

    final result = await _makeRobustApiCall(
      messages: messages,
      modelsToTry: _freeTextModels,
      temperature: 0.7,
      maxTokens: 1200,
      taskDescription: 'Koch-Hilfe',
      maxRetriesPerModel: 4,
    );
    return result ?? _getCookingFallback(message);
  }

  // ---------------------- Vision (FIXED WITH ROBUST RETRY) ----------------------
  Future<List<String>> extractIngredientsFromImage(Uint8List bytes) async {
    if (!hasVision) {
      _statusController.add('❌ Vision-Modell nicht verfügbar - API Key fehlt oder ungültig');
      return _generateMockIngredients();
    }

    final b64 = base64Encode(bytes);
    
    final messages = [
      {
        'role': 'user',
        'content': [
          {
            'type': 'text', 
            'text': 'Analysiere dieses Bild und erkenne alle sichtbaren Lebensmittel und Zutaten. Gib nur ein JSON-Array zurück mit deutschen Begriffen: ["zutat1", "zutat2", "zutat3"]. Keine Erklärungen, nur das JSON-Array.'
          },
          {
            'type': 'image_url', 
            'image_url': {
              'url': 'data:image/jpeg;base64,$b64',
              'detail': 'low'
            }
          }
        ]
      }
    ];

    // Now using the robust API call for vision too!
    final result = await _makeRobustApiCall(
      messages: messages,
      modelsToTry: _freeVisionModels,
      temperature: 0.2,
      maxTokens: 300,
      taskDescription: 'Bild-Analyse',
      maxRetriesPerModel: 4,
    );

    if (result != null) {
      // Try to extract JSON array from response
      final start = result.indexOf('[');
      final end = result.lastIndexOf(']');
      
      if (start != -1 && end != -1 && end > start) {
        try {
          final jsonStr = result.substring(start, end + 1);
          final arr = jsonDecode(jsonStr) as List;
          final ingredients = arr
              .map((e) => e.toString().toLowerCase().trim())
              .where((e) => e.isNotEmpty)
              .toSet()
              .toList();
          
          if (ingredients.isNotEmpty) {
            _statusController.add('✅ ${ingredients.length} Zutaten aus Vision API erkannt');
            return ingredients;
          }
        } catch (e) {
          _statusController.add('⚠️ Vision JSON Parse Fehler: $e');
          // Try to extract ingredients from plain text
          final words = result.toLowerCase().split(RegExp(r'[^a-züäöß\s]'));
          final commonIngredients = [
            'tomaten', 'zwiebeln', 'knoblauch', 'karotten', 'paprika',
            'salat', 'gurken', 'brokkoli', 'kartoffeln', 'nudeln',
            'reis', 'fleisch', 'hähnchen', 'fisch', 'eier', 'milch',
            'käse', 'butter', 'brot', 'äpfel', 'bananen', 'pilze',
            'spinat', 'möhren', 'zucchini', 'aubergine', 'champignons'
          ];
          
          final found = <String>[];
          for (final word in words) {
            for (final ing in commonIngredients) {
              if (word.contains(ing) || ing.contains(word)) {
                if (!found.contains(ing)) found.add(ing);
              }
            }
          }
          
          if (found.isNotEmpty) {
            _statusController.add('✅ ${found.length} Zutaten aus Text extrahiert');
            return found;
          }
        }
      }
    }
    
    _statusController.add('❌ Vision-Erkennung komplett fehlgeschlagen - verwende Mock-Daten');
    return _generateMockIngredients();
  }

  List<String> _generateMockIngredients() {
    final mockIngredients = [
      'tomaten', 'zwiebeln', 'knoblauch', 'basilikum',
      'mozzarella', 'nudeln', 'olivenöl', 'paprika',
      'karotten', 'brokkoli', 'hähnchenbrust', 'eier',
      'pilze', 'spinat', 'zucchini', 'käse', 'reis'
    ];
    
    final random = Random();
    final count = 3 + random.nextInt(5); // 3-7 ingredients
    final selected = <String>[];
    
    while (selected.length < count && selected.length < mockIngredients.length) {
      final ingredient = mockIngredients[random.nextInt(mockIngredients.length)];
      if (!selected.contains(ingredient)) {
        selected.add(ingredient);
      }
    }
    
    return selected;
  }

  // ---------------------- Recipes ----------------------
  Future<List<Map<String, dynamic>>> generateStructuredRecipes(List<String> ingredients) async {
    if (ingredients.isEmpty) return _generateSmarterFallbackRecipes(ingredients);

    final messages = [
      {
        'role': 'system',
        'content': '''Du bist ein professioneller Kochassistent. Erstelle 2-3 realistische deutsche Rezepte mit den gegebenen Zutaten.
        Antworte NUR mit einem gültigen JSON-Array in folgendem Format:
        [{"name":"Rezeptname","description":"Kurze Beschreibung","time":30,"difficulty":"Einfach","ingredients":["zutat1","zutat2"],"instructions":["schritt1","schritt2"]}]
        
        Verwende nur diese Schwierigkeitsgrade: Einfach, Mittel, Schwer
        Zeit in Minuten als Zahl.
        Alle Texte auf Deutsch.'''
      },
      {
        'role': 'user', 
        'content': 'Erstelle deutsche Rezepte mit diesen Zutaten: ${ingredients.join(", ")}'
      }
    ];

    final result = await _makeRobustApiCall(
      messages: messages,
      modelsToTry: _freeTextModels,
      temperature: 0.7,
      maxTokens: 2000,
      taskDescription: 'Rezept-Generierung',
      maxRetriesPerModel: 4,
    );

    if (result != null) {
      try {
        // Try to find and parse JSON array
        final start = result.indexOf('[');
        final end = result.lastIndexOf(']');
        
        if (start != -1 && end != -1 && end > start) {
          final jsonStr = result.substring(start, end + 1);
          final arr = jsonDecode(jsonStr) as List;
          
          final parsedRecipes = arr.map<Map<String, dynamic>>((r) {
            final recipe = r as Map<String, dynamic>;
            return {
              'name': recipe['name']?.toString() ?? 'Unbekanntes Rezept',
              'description': recipe['description']?.toString() ?? 'Leckeres Gericht',
              'time': _parseTime(recipe['time']),
              'difficulty': _parseDifficulty(recipe['difficulty']),
              'ingredients': _parseIngredients(recipe['ingredients'], ingredients),
              'instructions': _parseInstructions(recipe['instructions']),
              'source': 'ai_generated',
            };
          }).toList();
          
          if (parsedRecipes.isNotEmpty) {
            _statusController.add('✅ ${parsedRecipes.length} Rezepte generiert');
            return parsedRecipes;
          }
        }
      } catch (e) {
        _statusController.add('⚠️ JSON Parse Fehler bei Rezepten: $e');
      }
    }

    _statusController.add('📝 Verwende Fallback-Rezepte');
    return _generateSmarterFallbackRecipes(ingredients);
  }

  int _parseTime(dynamic timeValue) {
    if (timeValue is int) return timeValue;
    if (timeValue is String) {
      final match = RegExp(r'(\d+)').firstMatch(timeValue);
      if (match != null) return int.tryParse(match.group(1)!) ?? 30;
    }
    return 30;
  }

  String _parseDifficulty(dynamic difficultyValue) {
    final str = difficultyValue?.toString().toLowerCase() ?? '';
    if (str.contains('schwer') || str.contains('hard') || str.contains('difficult')) return 'Schwer';
    if (str.contains('mittel') || str.contains('medium') || str.contains('intermediate')) return 'Mittel';
    return 'Einfach';
  }

  List<String> _parseIngredients(dynamic ingredientsValue, List<String> originalIngredients) {
    if (ingredientsValue is List) {
      final parsed = ingredientsValue.map((e) => e.toString()).toList();
      if (parsed.isNotEmpty) return parsed;
    }
    return [...originalIngredients, 'Salz', 'Pfeffer', 'Öl'];
  }

  List<String> _parseInstructions(dynamic instructionsValue) {
    if (instructionsValue is List) {
      final parsed = instructionsValue.map((e) => e.toString()).toList();
      if (parsed.isNotEmpty) return parsed;
    }
    return [
      'Alle Zutaten vorbereiten',
      'Nach Anleitung zubereiten',
      'Mit Gewürzen abschmecken',
      'Heiß servieren'
    ];
  }

  // ---------------------- Helpers ----------------------
  bool _isCookingRelated(String msg) {
    final lower = msg.toLowerCase();
    final cookingKeywords = [
      'kochen', 'rezept', 'essen', 'zutaten', 'küche', 'backen', 'braten', 
      'grillen', 'pasta', 'nudeln', 'reis', 'fleisch', 'gemüse', 'salat', 
      'suppe', 'sauce', 'brot', 'frühstück', 'mittagessen', 'abendessen',
      'gewürz', 'kräuter', 'ofen', 'pfanne', 'topf', 'messer', 'schneiden',
      'rühren', 'mischen', 'würzen', 'schmecken', 'servieren', 'garnieren',
      'speichern', 'speichere', 'speichern', 'save', 'saven', 'merken',
      'behalten', 'sammlung', 'hinzufügen', 'rezeptbuch', 'favorit'
    ];
    
    return cookingKeywords.any((keyword) => lower.contains(keyword));
  }

  String _getNonCookingResponse(String msg) {
    final lower = msg.toLowerCase();
    if (lower.contains('mathe') || lower.contains('rechnen')) {
      return 'Ich bin Koch, kein Mathematiker – außer beim Umrechnen von Mengen! Lass uns lieber über Rezepte sprechen.';
    }
    if (lower.contains('sport') || lower.contains('fitness')) {
      return 'Sport? Mein einziges Training ist das Schwingen des Kochlöffels! Erzähl mir lieber, was du kochen möchtest.';
    }
    if (lower.contains('politik')) {
      return 'Politik interessiert mich nicht – meine einzige Partei ist die des guten Essens! Was kann ich dir in der Küche helfen?';
    }
    if (lower.contains('wetter')) {
      return 'Das Wetter kann ich dir nicht sagen, aber ich kann dir ein Rezept für jede Wetterlage empfehlen! Was passt heute?';
    }
    return 'Ich helfe nur beim Kochen und mit Rezepten. Erzähl mir, was du gerne essen möchtest!';
  }

  String _getCookingFallback(String msg) {
    return 'Entschuldigung, ich hatte gerade technische Probleme. Erzähl mir mehr über deine Zutaten oder was du kochen möchtest – dann helfe ich dir gerne weiter!';
  }

  String _getChatFallback(String msg) {
    return 'Es tut mir leid, ich hatte gerade Verbindungsprobleme. Aber sag mir: Was möchtest du heute kochen? Ich helfe dir gerne dabei!';
  }

  // ---------------------- Fallback Recipes ----------------------
  List<Map<String, dynamic>> _generateSmarterFallbackRecipes(List<String> ingredients) {
    if (ingredients.isEmpty) {
      return [
        {
          'name': 'Einfaches Alltagsgericht',
          'description': 'Schnelles Gericht mit verfügbaren Zutaten',
          'time': 15,
          'difficulty': 'Einfach',
          'ingredients': ['Grundzutaten', 'Salz', 'Pfeffer', 'Öl'],
          'instructions': [
            'Alle verfügbaren Zutaten vorbereiten',
            'In einer Pfanne mit etwas Öl anbraten',
            'Mit Salz und Pfeffer würzen',
            'Heiß servieren'
          ],
          'source': 'fallback',
        }
      ];
    }

    final main = ingredients.first;
    final recipes = <Map<String, dynamic>>[];

    // Recipe 1: Simple pan dish
    recipes.add({
      'name': '${_capitalize(main)}-Pfanne',
      'description': 'Einfache und schnelle Pfanne mit $main',
      'time': 20,
      'difficulty': 'Einfach',
      'ingredients': [...ingredients, 'Salz', 'Pfeffer', 'Olivenöl', 'Zwiebeln'],
      'instructions': [
        '$main und andere Zutaten waschen und vorbereiten',
        'Zwiebeln in einer Pfanne mit Olivenöl anbraten',
        '$main hinzugeben und mitbraten',
        'Mit Salz und Pfeffer würzen',
        'Alles zusammen 10-15 Minuten braten',
        'Heiß servieren'
      ],
      'source': 'fallback',
    });

    // Recipe 2: Salad if suitable ingredients
    if (ingredients.any((ing) => ['salat', 'tomaten', 'gurken', 'paprika'].contains(ing.toLowerCase()))) {
      recipes.add({
        'name': 'Frischer ${_capitalize(main)}-Salat',
        'description': 'Gesunder Salat mit frischen Zutaten',
        'time': 10,
        'difficulty': 'Einfach',
        'ingredients': [...ingredients, 'Salatdressing', 'Olivenöl', 'Essig'],
        'instructions': [
          'Alle Salatzutaten gründlich waschen',
          'Gemüse in mundgerechte Stücke schneiden',
          'In eine große Schüssel geben',
          'Mit Olivenöl und Essig anmachen',
          'Gut durchmischen und servieren'
        ],
        'source': 'fallback',
      });
    }

    return recipes;
  }

  String _capitalize(String text) {
    if (text.isEmpty) return text;
    return text[0].toUpperCase() + text.substring(1).toLowerCase();
  }

  void dispose() {
    _statusController.close();
  }
}