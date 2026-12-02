// lib/main.dart
// ChefMate – camera + AI (vision + recipes) + Firebase auth (web & mobile)
// Uses AiService for recognition from image bytes and for recipe generation.
// Uses RecipeRepository (Firestore) for persistence.

import 'dart:async';
import 'dart:io' show File;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';

import 'package:camera/camera.dart';
import 'package:image_picker/image_picker.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:permission_handler/permission_handler.dart';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

import 'firebase_options.dart';
import 'services/ai_services.dart';
import 'services/recipe_repository.dart';

// --------------------------------- MAIN ---------------------------------
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  try {
    await dotenv.load(fileName: '.env');
  } catch (_) {}

  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  FirebaseFirestore.instance.settings =
      const Settings(persistenceEnabled: true, cacheSizeBytes: Settings.CACHE_SIZE_UNLIMITED);

  final cameras = kIsWeb ? <CameraDescription>[] : await availableCameras();

  runApp(ChefMateApp(cameras: cameras));
}

// --------------------------------- APP ---------------------------------
class ChefMateApp extends StatelessWidget {
  final List<CameraDescription> cameras;
  const ChefMateApp({super.key, required this.cameras});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'ChefMate',
      theme: ThemeData(colorSchemeSeed: Colors.orange, useMaterial3: true),
      routes: {
        '/': (c) => const AuthGate(),
        '/home': (c) => HomeScreen(cameras: cameras),
        '/camera': (c) => CameraScreen(cameras: cameras),
        '/recipes': (c) => const RecipesScreen(),
        '/profile': (c) => const ProfileScreen(),
        '/shopping': (c) => const ShoppingListScreen(),
        '/chat': (c) => const ConversationalChefScreen(),
      },
    );
  }
}

// ---------------------- AUTH ----------------------
class AuthGate extends StatelessWidget {
  const AuthGate({super.key});

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<User?>(
      stream: FirebaseAuth.instance.authStateChanges(),
      builder: (context, snap) {
        if (snap.connectionState == ConnectionState.waiting) {
          return const Scaffold(body: Center(child: CircularProgressIndicator()));
        }
        if (snap.hasData) return const _HomeRedirect();
        return const SignInScreen();
      },
    );
  }
}

class _HomeRedirect extends StatelessWidget {
  const _HomeRedirect();
  @override
  Widget build(BuildContext context) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      Navigator.of(context).pushReplacementNamed('/home');
    });
    return const Scaffold(body: SizedBox());
  }
}

class SignInScreen extends StatefulWidget {
  const SignInScreen({super.key});
  @override
  State<SignInScreen> createState() => _SignInScreenState();
}

class _SignInScreenState extends State<SignInScreen> {
  final _email = TextEditingController();
  final _pass = TextEditingController();
  bool _loading = false;
  String? _error;

  Future<void> _signInWithEmail(bool register) async {
    setState(() { _loading = true; _error = null; });
    try {
      if (register) {
        await FirebaseAuth.instance.createUserWithEmailAndPassword(
          email: _email.text.trim(), password: _pass.text.trim());
      } else {
        await FirebaseAuth.instance.signInWithEmailAndPassword(
          email: _email.text.trim(), password: _pass.text.trim());
      }
    } on FirebaseAuthException catch (e) {
      setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _signInWithGoogle() async {
    setState(() { _loading = true; _error = null; });
    try {
      if (kIsWeb) {
        await FirebaseAuth.instance.signInWithPopup(GoogleAuthProvider());
      } else {
        final google = await GoogleSignIn().signIn();
        if (google == null) return;
        final auth = await google.authentication;
        final cred = GoogleAuthProvider.credential(
          accessToken: auth.accessToken, idToken: auth.idToken);
        await FirebaseAuth.instance.signInWithCredential(cred);
      }
    } on FirebaseAuthException catch (e) {
      setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SizedBox(height: 12),
                Text('ChefMate',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.displaySmall?.copyWith(fontWeight: FontWeight.bold)),
                const SizedBox(height: 24),
                TextField(controller: _email, decoration: const InputDecoration(labelText: 'Email', border: OutlineInputBorder())),
                const SizedBox(height: 12),
                TextField(controller: _pass, obscureText: true, decoration: const InputDecoration(labelText: 'Password', border: OutlineInputBorder())),
                const SizedBox(height: 12),
                if (_error != null) Text(_error!, style: const TextStyle(color: Colors.red)),
                const SizedBox(height: 12),
                FilledButton(
                  onPressed: _loading ? null : () => _signInWithEmail(false),
                  child: _loading ? const CircularProgressIndicator() : const Text('Login'),
                ),
                const SizedBox(height: 8),
                OutlinedButton(onPressed: _loading ? null : () => _signInWithEmail(true), child: const Text('Register')),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: _loading ? null : _signInWithGoogle,
                  icon: const Icon(Icons.login),
                  label: const Text('Sign in with Google'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ---------------------- HOME ----------------------
class HomeScreen extends StatefulWidget {
  final List<CameraDescription> cameras;
  const HomeScreen({super.key, required this.cameras});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _index = 0;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: IndexedStack(index: _index, children: [
        _buildHome(),
        CameraScreen(cameras: widget.cameras),
        const RecipesScreen(),
        const ProfileScreen(),
      ]),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (i) => setState(() => _index = i),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.home), label: 'Home'),
          NavigationDestination(icon: Icon(Icons.camera_alt), label: 'Scan'),
          NavigationDestination(icon: Icon(Icons.restaurant), label: 'Rezepte'),
          NavigationDestination(icon: Icon(Icons.person), label: 'Profil'),
        ],
      ),
      floatingActionButton: _index == 0
          ? FloatingActionButton.extended(
              heroTag: 'chefChatFab',
              onPressed: () => Navigator.pushNamed(context, '/chat'),
              icon: const Icon(Icons.chat_bubble_outline),
              label: const Text('Chef-KI'),
            )
          : null,
    );
  }

  Widget _buildHome() {
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Colors.orange, Colors.deepOrange]),
      ),
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const SizedBox(height: 24),
            const Text('Willkommen bei', style: TextStyle(color: Colors.white70, fontSize: 22)),
            const Text('ChefMate', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 44)),
            const Text('Dein KI-Kochassistent', style: TextStyle(color: Colors.white70)),
            const SizedBox(height: 28),
            Card(
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              child: ListTile(
                leading: const Icon(Icons.camera_alt, color: Colors.orange),
                title: const Text('Zutaten scannen'),
                subtitle: const Text('Fotografiere deinen Kühlschrank'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => setState(() => _index = 1),
              ),
            ),
            const SizedBox(height: 12),
            Card(
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              child: ListTile(
                leading: const Icon(Icons.auto_awesome, color: Colors.orange),
                title: const Text('Chef-KI Chat'),
                subtitle: const Text('Rede mit deinem KI-Koch'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.pushNamed(context, '/chat'),
              ),
            ),
            const Spacer(),
            Center(
              child: OutlinedButton.icon(
                onPressed: () async { await FirebaseAuth.instance.signOut(); },
                icon: const Icon(Icons.logout),
                label: const Text('Logout'),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}

// ---------------------- CAMERA SCREEN - DIREKTER ÜBERGANG ZU REZEPTEN ----------------------
class CameraScreen extends StatefulWidget {
  final List<CameraDescription> cameras;
  const CameraScreen({super.key, required this.cameras});

  @override
  State<CameraScreen> createState() => _CameraScreenState();
}

class _CameraScreenState extends State<CameraScreen> {
  CameraController? _controller;
  bool _busy = false;
  List<String> _detected = [];
  bool _permissionGranted = false;
  String? _error;
  final _ai = AiService();

  @override
  void initState() {
    super.initState();
    _initCamera();
  }

  Future<void> _initCamera() async {
    if (kIsWeb) {
      setState(() => _permissionGranted = true);
      return;
    }

    final status = await Permission.camera.request();
    if (status != PermissionStatus.granted) {
      setState(() {
        _error = 'Kamera-Berechtigung verweigert';
        _permissionGranted = false;
      });
      return;
    }

    setState(() => _permissionGranted = true);

    if (widget.cameras.isNotEmpty) {
      try {
        _controller = CameraController(
          widget.cameras.first,
          ResolutionPreset.medium,
          enableAudio: false,
        );

        await _controller!.initialize();

        if (mounted) {
          setState(() => _error = null);
        }
      } catch (e) {
        setState(() => _error = 'Kamera-Fehler: $e');
      }
    } else {
      setState(() => _error = 'Keine Kamera gefunden');
    }
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Zutaten scannen')),
      body: _buildBody(),
      floatingActionButton: _buildFAB(),
      floatingActionButtonLocation: FloatingActionButtonLocation.centerFloat,
    );
  }

  Widget _buildBody() {
    if (!_permissionGranted) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.camera_alt, size: 64, color: Colors.grey),
            const SizedBox(height: 16),
            Text(_error ?? 'Kamera-Berechtigung erforderlich'),
            const SizedBox(height: 16),
            ElevatedButton(
              onPressed: _initCamera,
              child: const Text('Berechtigung anfordern'),
            ),
          ],
        ),
      );
    }

    final Widget preview;
    if (kIsWeb) {
      preview = _webPlaceholder();
    } else if (_controller != null && _controller!.value.isInitialized) {
      preview = CameraPreview(_controller!);
    } else {
      preview = _loadingPlaceholder();
    }

    return Stack(
      children: [
        Positioned.fill(
          child: Container(
            color: Colors.black,
            child: preview,
          ),
        ),
        if (!kIsWeb && _controller?.value.isInitialized == true)
          Positioned.fill(
            child: IgnorePointer(
              child: Padding(
                padding: const EdgeInsets.all(50),
                child: Container(
                  decoration: BoxDecoration(
                    border: Border.all(color: Colors.orange, width: 3),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: const Center(
                    child: Text(
                      'Zutaten hier positionieren',
                      style: TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                        backgroundColor: Colors.black54,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        if (_detected.isNotEmpty) _buildDetectedIngredients(),
        if (_error != null && _permissionGranted) _buildErrorOverlay(),
      ],
    );
  }

  Widget _webPlaceholder() {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: const [
          Icon(Icons.upload, color: Colors.white54, size: 100),
          SizedBox(height: 16),
          Text(
            'Web: Foto hochladen',
            style: TextStyle(color: Colors.white70, fontSize: 18),
          ),
        ],
      ),
    );
  }

  Widget _loadingPlaceholder() {
    return const Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          CircularProgressIndicator(color: Colors.white),
          SizedBox(height: 16),
          Text(
            'Lade Kamera...',
            style: TextStyle(color: Colors.white70, fontSize: 18),
          ),
        ],
      ),
    );
  }

  Widget _buildDetectedIngredients() {
    return Positioned(
      top: 24, left: 16, right: 16,
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Erkannte Zutaten:', style: TextStyle(fontWeight: FontWeight.bold)),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                children: _detected.map((e) => Chip(
                  label: Text(e),
                  backgroundColor: Colors.orange.withOpacity(0.2),
                )).toList(),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: FilledButton(
                      onPressed: () => _generateRecipesDirect(),
                      child: const Text('Rezepte generieren'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton(
                    onPressed: () => setState(() => _detected.clear()),
                    child: const Icon(Icons.clear),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildErrorOverlay() {
    return Positioned(
      top: 100, left: 16, right: 16,
      child: Card(
        color: Colors.red.shade100,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            children: [
              Text(_error!, style: const TextStyle(color: Colors.red)),
              const SizedBox(height: 8),
              ElevatedButton(
                onPressed: _initCamera,
                child: const Text('Nochmal versuchen'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget? _buildFAB() {
    if (!_permissionGranted) return null;

    if (kIsWeb) {
      return FloatingActionButton.extended(
        heroTag: 'cameraFab',
        onPressed: _busy ? null : _pickImageWeb,
        icon: _busy ? const CircularProgressIndicator() : const Icon(Icons.upload),
        label: Text(_busy ? 'Analysiere...' : 'Foto hochladen'),
      );
    }

    return FloatingActionButton.extended(
      heroTag: 'cameraFab',
      onPressed: _busy ? null : _capturePhoto,
      icon: _busy ? const CircularProgressIndicator() : const Icon(Icons.camera),
      label: Text(_busy ? 'Analysiere...' : 'Foto aufnehmen'),
    );
  }

  Future<void> _pickImageWeb() async {
    setState(() => _busy = true);
    try {
      final picker = ImagePicker();
      final image = await picker.pickImage(source: ImageSource.gallery);

      if (image == null) return;

      final bytes = await image.readAsBytes();

      final detected = await _ai.extractIngredientsFromImage(bytes);
      setState(() {
        _detected = detected;
        _error = detected.isEmpty ? 'Keine Zutaten erkannt' : null;
      });

    } catch (e) {
      setState(() => _error = 'Fehler: $e');
    } finally {
      setState(() => _busy = false);
    }
  }

  Future<void> _capturePhoto() async {
    if (_controller == null || !_controller!.value.isInitialized) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Kamera nicht bereit'))
        );
      }
      return;
    }

    setState(() => _busy = true);
    try {
      final image = await _controller!.takePicture();

      final bytes = await File(image.path).readAsBytes();

      final detected = await _ai.extractIngredientsFromImage(bytes);

      setState(() {
        _detected = detected;
        _error = detected.isEmpty ? 'Keine Zutaten erkannt' : null;
      });

    } catch (e) {
      setState(() => _error = 'Foto-Fehler: $e');
    } finally {
      setState(() => _busy = false);
    }
  }

  void _generateRecipesDirect() {
    Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => GeneratedRecipesScreen(ingredients: _detected),
    ));
  }
}

// ---------------------- CONVERSATIONAL CHEF ----------------------
class ConversationalChefScreen extends StatefulWidget {
  const ConversationalChefScreen({super.key});

  @override
  State<ConversationalChefScreen> createState() => _ConversationalChefScreenState();
}

class _ConversationalChefScreenState extends State<ConversationalChefScreen> {
  final _ai = AiService();
  final _controller = TextEditingController();
  final _scrollController = ScrollController();

  bool _busy = false;
  List<Map<String, dynamic>> _conversation = [];
  Map<String, dynamic>? _currentRecipe; // Track current recipe being discussed

  @override
  void initState() {
    super.initState();
    _conversation.add({
      'role': 'assistant',
      'content': 'Hallo! Ich bin dein persönlicher KI-Koch. Ich helfe dir bei allem rund ums Kochen, Rezepte, Küchentechniken und kulinarische Fragen. Was kann ich heute für dich tun?',
      'timestamp': DateTime.now(),
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Chef-KI Chat'),
        actions: [
          IconButton(
            onPressed: _clearConversation,
            icon: const Icon(Icons.refresh),
            tooltip: 'Neues Gespräch',
          ),
        ],
      ),
      body: Column(
        children: [
          Expanded(child: _buildConversation()),
          _buildInputSection(),
        ],
      ),
    );
  }

  Widget _buildConversation() {
    return ListView.builder(
      controller: _scrollController,
      padding: const EdgeInsets.all(16),
      itemCount: _conversation.length,
      itemBuilder: (context, index) {
        final message = _conversation[index];
        final isUser = message['role'] == 'user';

        return Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (!isUser) ...[
                CircleAvatar(
                  backgroundColor: Colors.orange.withOpacity(0.2),
                  child: const Icon(Icons.restaurant, color: Colors.orange),
                ),
                const SizedBox(width: 12),
              ],
              Expanded(
                child: Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: isUser
                        ? Colors.blue.withOpacity(0.1)
                        : Colors.grey.withOpacity(0.05),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: isUser
                          ? Colors.blue.withOpacity(0.3)
                          : Colors.grey.withOpacity(0.2),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        isUser ? 'Du' : 'Chef-KI',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          color: isUser ? Colors.blue : Colors.orange,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        message['content'],
                        style: const TextStyle(fontSize: 16),
                      ),
                    ],
                  ),
                ),
              ),
              if (isUser) ...[
                const SizedBox(width: 12),
                CircleAvatar(
                  backgroundColor: Colors.blue.withOpacity(0.2),
                  child: const Icon(Icons.person, color: Colors.blue),
                ),
              ],
            ],
          ),
        );
      },
    );
  }

  Widget _buildInputSection() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Theme.of(context).cardColor,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.1),
            blurRadius: 4,
            offset: const Offset(0, -2),
          ),
        ],
      ),
      child: SafeArea(
        child: Row(
          children: [
            Expanded(
              child: TextField(
                controller: _controller,
                minLines: 1,
                maxLines: 4,
                decoration: InputDecoration(
                  hintText: 'Frag mich alles über Kochen und Rezepte...',
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(25),
                  ),
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 20,
                    vertical: 12,
                  ),
                ),
                onSubmitted: _busy ? null : (_) => _sendMessage(),
              ),
            ),
            const SizedBox(width: 12),
            Container(
              decoration: const BoxDecoration(
                color: Colors.orange,
                shape: BoxShape.circle,
              ),
              child: IconButton(
                onPressed: _busy ? null : _sendMessage,
                icon: _busy
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Icon(Icons.send, color: Colors.white),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _sendMessage() async {
    final userMessage = _controller.text.trim();
    if (userMessage.isEmpty || _busy) return;

    // Save keywords
    if (_checkForSaveKeywords(userMessage) && _currentRecipe != null) {
      await _saveCurrentRecipe();
      return;
    }

    setState(() {
      _conversation.add({
        'role': 'user',
        'content': userMessage,
        'timestamp': DateTime.now(),
      });
      _busy = true;
    });

    _controller.clear();
    _scrollToBottom();

    try {
      final history = _conversation
          .where((msg) => msg['role'] != null && msg['content'] != null)
          .map((msg) => {
                'role': msg['role'] as String,
                'content': msg['content'] as String,
              })
          .toList();

      final aiResponse = await _ai.getChatResponseRestricted(userMessage, history);

      _extractRecipeFromResponse(aiResponse);

      setState(() {
        _conversation.add({
          'role': 'assistant',
          'content': aiResponse,
          'timestamp': DateTime.now(),
        });
      });
    } catch (_) {
      setState(() {
        _conversation.add({
          'role': 'assistant',
          'content': 'Entschuldigung, da ist etwas schiefgelaufen. Kannst du es nochmal versuchen?',
          'timestamp': DateTime.now(),
        });
      });
    } finally {
      setState(() => _busy = false);
      _scrollToBottom();
    }
  }

  bool _checkForSaveKeywords(String message) {
    final saveKeywords = [
      'speicher', 'speichere', 'speichern', 'save', 'saven', 'merken',
      'behalten', 'sammlung', 'hinzufügen', 'rezeptbuch', 'favorit', 'sicher'
    ];

    final lowerMessage = message.toLowerCase();
    return saveKeywords.any((keyword) => lowerMessage.contains(keyword));
  }

  void _extractRecipeFromResponse(String response) {
    if (response.contains('Zutaten:') || response.contains('Rezept für') ||
        (response.contains('Min') && response.contains('Schritte'))) {
      final lines = response.split('\n');
      String? name;
      List<String> ingredients = [];
      List<String> instructions = [];

      for (int i = 0; i < lines.length; i++) {
        final line = lines[i].trim();
        if (line.contains('Rezept für') || (i == 0 && line.isNotEmpty)) {
          name = line.replaceAll('Rezept für ', '').replaceAll(':', '');
        }
        if (line.toLowerCase().contains('zutaten') && i + 1 < lines.length) {
          for (int j = i + 1; j < lines.length && !lines[j].toLowerCase().contains('zubereitung'); j++) {
            if (lines[j].trim().isNotEmpty) ingredients.add(lines[j].trim());
          }
        }
        if (line.toLowerCase().contains('zubereitung') && i + 1 < lines.length) {
          for (int j = i + 1; j < lines.length; j++) {
            if (lines[j].trim().isNotEmpty) instructions.add(lines[j].trim());
          }
        }
      }

      if (name != null && ingredients.isNotEmpty) {
        _currentRecipe = {
          'name': name,
          'description': 'Vom Chef-KI Chat erstellt',
          'time': 30,
          'difficulty': 'Mittel',
          'ingredients': ingredients,
          'instructions': instructions.isEmpty ? ['Siehe Chat für Details'] : instructions,
          'source': 'chat',
        };
      }
    }
  }

  Future<void> _saveCurrentRecipe() async {
    if (_currentRecipe == null) {
      setState(() {
        _conversation.add({
          'role': 'assistant',
          'content': 'Ich habe gerade kein Rezept zum Speichern. Lass uns erst ein Rezept besprechen!',
          'timestamp': DateTime.now(),
        });
      });
      _scrollToBottom();
      return;
    }

    try {
      final id = await RecipeRepository.instance.saveRecipe(_currentRecipe!);
      setState(() {
        _conversation.add({
          'role': 'assistant',
          'content': 'Perfekt! Ich habe das Rezept "${_currentRecipe!['name']}" gespeichert.',
          'timestamp': DateTime.now(),
        });
        _currentRecipe = null;
      });
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Rezept gespeichert (ID: $id)!'), backgroundColor: Colors.green),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Speichern fehlgeschlagen: $e'), backgroundColor: Colors.red),
        );
      }
    }

    _scrollToBottom();
  }

  void _clearConversation() {
    setState(() {
      _conversation.clear();
      _conversation.add({
        'role': 'assistant',
        'content': 'Neues Gespräch! Ich helfe dir gerne bei allem rund ums Kochen. Was möchtest du heute zubereiten?',
        'timestamp': DateTime.now(),
      });
      _currentRecipe = null;
    });
    _scrollToBottom();
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOut,
        );
      }
    });
  }
}

// ---------------------- RECIPE GENERATION SCREEN ----------------------
class GeneratedRecipesScreen extends StatefulWidget {
  final List<String> ingredients;
  const GeneratedRecipesScreen({super.key, required this.ingredients});

  @override
  State<GeneratedRecipesScreen> createState() => _GeneratedRecipesScreenState();
}

class _GeneratedRecipesScreenState extends State<GeneratedRecipesScreen> {
  bool _loading = true;
  List<Map<String, dynamic>> _recipes = [];
  String? _error;
  final _ai = AiService();

  @override
  void initState() {
    super.initState();
    _fetchRecipes();
  }

  Future<void> _fetchRecipes() async {
    try {
      // Now using the correct method that exists in AiService
      final response = await _ai.generateStructuredRecipes(widget.ingredients);
      if (mounted) {
        setState(() {
          _recipes = response;
          _loading = false;
        });
      }
    } catch (e) {
      // ignore: avoid_print
      print('Error generating recipes: $e');
      if (mounted) {
        setState(() {
          _error = 'Fehler beim Generieren: $e';
          _recipes = _generateFallbackRecipes();
          _loading = false;
        });
      }
    }
  }

  List<Map<String, dynamic>> _generateFallbackRecipes() {
    final mainIngredient = widget.ingredients.isNotEmpty ? widget.ingredients.first : 'Zutaten';

    return [
      {
        'name': '$mainIngredient-Pfanne',
        'description': 'Schnelle Pfanne mit $mainIngredient',
        'time': 20,
        'difficulty': 'Einfach',
        'ingredients': [...widget.ingredients, 'Salz', 'Pfeffer', 'Öl'],
        'instructions': [
          'Alle Zutaten vorbereiten',
          '$mainIngredient in einer Pfanne mit Öl anbraten',
          'Mit Salz, Pfeffer und Kräutern würzen',
          'Kurz köcheln lassen und servieren'
        ],
        'source': 'fallback',
      },
    ];
  }

  Future<void> _saveRecipe(Map<String, dynamic> recipe) async {
    try {
      await RecipeRepository.instance.saveRecipe(recipe);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('${recipe['name']} gespeichert!'),
            backgroundColor: Colors.green,
            duration: const Duration(seconds: 2),
          ),
        );
      }
    } catch (e) {
      // ignore: avoid_print
      print('Error saving recipe: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Fehler beim Speichern: $e'),
            backgroundColor: Colors.red,
            duration: const Duration(seconds: 3),
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Rezeptvorschläge')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : Column(
              children: [
                if (widget.ingredients.isNotEmpty)
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(16),
                    child: Card(
                      color: Colors.orange.withOpacity(0.1),
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text('Deine Zutaten:', style: TextStyle(fontWeight: FontWeight.bold)),
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 8,
                              children: widget.ingredients
                                  .map((e) => Chip(
                                        label: Text(e),
                                        backgroundColor: Colors.orange.withOpacity(0.2),
                                      ))
                                  .toList(),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.all(12),
                    child: Text(_error!, style: const TextStyle(color: Colors.red)),
                  ),
                Expanded(
                  child: ListView.builder(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    itemCount: _recipes.length,
                    itemBuilder: (c, i) => Padding(
                      padding: const EdgeInsets.only(bottom: 16),
                      child: RecipeCard(
                        recipe: _recipes[i],
                        onSave: () => _saveRecipe(_recipes[i]), // uses the corrected method
                      ),
                    ),
                  ),
                ),
              ],
            ),
    );
  }
}

// ---------------------- RecipeCard (stateful with saving spinner) ----------------------
class RecipeCard extends StatefulWidget {
  final Map<String, dynamic> recipe;
  // Make this a Future-returning callback so it can be awaited cleanly.
  final Future<void> Function()? onSave;
  const RecipeCard({super.key, required this.recipe, this.onSave});

  @override
  State<RecipeCard> createState() => _RecipeCardState();
}

class _RecipeCardState extends State<RecipeCard> {
  bool _saving = false;

  @override
  Widget build(BuildContext context) {
    return Card(
      elevation: 2,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 60,
                  height: 60,
                  decoration: BoxDecoration(
                      color: Colors.orange.withOpacity(0.1),
                      borderRadius: BorderRadius.circular(12)),
                  child: const Icon(Icons.restaurant, size: 30, color: Colors.orange),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(widget.recipe['name'] ?? 'Rezept',
                          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
                      const SizedBox(height: 4),
                      Text(widget.recipe['description'] ?? ''),
                      const SizedBox(height: 4),
                      Row(children: [
                        const Icon(Icons.timer, size: 16, color: Colors.grey),
                        const SizedBox(width: 4),
                        Text('${widget.recipe['time'] ?? 20} Min'),
                        const SizedBox(width: 12),
                        const Icon(Icons.local_fire_department, size: 16, color: Colors.grey),
                        const SizedBox(width: 4),
                        Text('${widget.recipe['difficulty'] ?? 'Einfach'}'),
                      ])
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => Navigator.push(
                      context,
                      MaterialPageRoute(builder: (_) => RecipeDetailScreen(recipe: widget.recipe)),
                    ),
                    child: const Text('Details'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton.icon(
                    onPressed: _saving ? null : _handleSave,
                    icon: _saving
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                          )
                        : const Icon(Icons.bookmark_add, size: 18),
                    label: Text(_saving ? 'Speichert...' : 'Speichern'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _handleSave() async {
    if (widget.onSave == null || _saving) return;

    setState(() => _saving = true);

    try {
      await widget.onSave!();
    } finally {
      if (mounted) {
        setState(() => _saving = false);
      }
    }
  }
}

// ---------------------- UPDATED RECIPES SCREEN (Firestore) ----------------------
class RecipesScreen extends StatelessWidget {
  const RecipesScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Meine Rezepte'),
        actions: [
          IconButton(
            onPressed: () async {
              await RecipeRepository.instance.clearAll();
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Alle Rezepte gelöscht')),
                );
              }
            },
            icon: const Icon(Icons.delete_outline),
            tooltip: 'Alle löschen',
          ),
        ],
      ),
      body: StreamBuilder<List<Map<String, dynamic>>>(
        stream: RecipeRepository.instance.watchSavedRecipes(),
        builder: (context, snap) {
          if (snap.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snap.hasError) {
            return Center(child: Text('Fehler: ${snap.error}'));
          }
          final savedRecipes = snap.data ?? [];
          if (savedRecipes.isEmpty) {
            return const Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.restaurant_menu, size: 64, color: Colors.grey),
                  SizedBox(height: 16),
                  Text('Noch keine gespeicherten Rezepte'),
                  SizedBox(height: 8),
                  Text('Speichere Rezepte aus dem Chat oder Camera!', style: TextStyle(color: Colors.grey)),
                ],
              ),
            );
          }
          return ListView.builder(
            padding: const EdgeInsets.all(16),
            itemCount: savedRecipes.length,
            itemBuilder: (context, index) {
              final recipe = savedRecipes[index];
              return Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: SavedRecipeCard(
                  recipe: recipe,
                  onDelete: () async {
                    await RecipeRepository.instance.deleteRecipe(recipe['id']);
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('Rezept gelöscht')),
                      );
                    }
                  },
                ),
              );
            },
          );
        },
      ),
    );
  }
}

class SavedRecipeCard extends StatelessWidget {
  final Map<String, dynamic> recipe;
  final VoidCallback onDelete;

  const SavedRecipeCard({super.key, required this.recipe, required this.onDelete});

  @override
  Widget build(BuildContext context) {
    return Card(
      child: ListTile(
        leading: CircleAvatar(
          backgroundColor: Colors.orange.withOpacity(0.2),
          child: const Icon(Icons.restaurant, color: Colors.orange),
        ),
        title: Text((recipe['name'] ?? 'Rezept').toString()),
        subtitle: Text((recipe['description'] ?? '').toString()),
        trailing: PopupMenuButton(
          itemBuilder: (context) => const [
            PopupMenuItem(
              value: 'delete',
              child: Row(
                children: [
                  Icon(Icons.delete, color: Colors.red),
                  SizedBox(width: 8),
                  Text('Löschen'),
                ],
              ),
            ),
          ],
          onSelected: (value) {
            if (value == 'delete') onDelete();
          },
        ),
        onTap: () => Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => RecipeDetailScreen(recipe: recipe)),
        ),
      ),
    );
  }
}

// ---------------------- OTHER SCREENS ----------------------
class ProfileScreen extends StatelessWidget {
  const ProfileScreen({super.key});
  @override
  Widget build(BuildContext context) {
    final user = FirebaseAuth.instance.currentUser;
    return Scaffold(
      appBar: AppBar(title: const Text('Profil')),
      body: Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          CircleAvatar(
            radius: 40,
            backgroundColor: Colors.orange.withOpacity(0.2),
            child: const Icon(Icons.person, size: 40, color: Colors.orange),
          ),
          const SizedBox(height: 16),
          Text(
            user?.displayName ?? user?.email ?? 'Gast',
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
          ),
          if (user?.email != null)
            Text(
              user!.email!,
              style: TextStyle(color: Colors.grey.shade600),
            ),
          const SizedBox(height: 24),
          FilledButton.icon(
            onPressed: () async { await FirebaseAuth.instance.signOut(); },
            icon: const Icon(Icons.logout),
            label: const Text('Logout'),
          ),
        ]),
      ),
    );
  }
}

class ShoppingListScreen extends StatelessWidget {
  const ShoppingListScreen({super.key});
  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Einkaufsliste')),
        body: const Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.shopping_cart, size: 64, color: Colors.grey),
              SizedBox(height: 16),
              Text('Einkaufsliste – bald verfügbar'),
            ],
          ),
        ),
      );
}

// ---------------------- RECIPE DETAIL ----------------------
class RecipeDetailScreen extends StatefulWidget {
  final Map<String, dynamic> recipe;
  const RecipeDetailScreen({super.key, required this.recipe});
  @override
  State<RecipeDetailScreen> createState() => _RecipeDetailScreenState();
}

class _RecipeDetailScreenState extends State<RecipeDetailScreen> {
  @override
  Widget build(BuildContext context) {
    final List ings = widget.recipe['ingredients'] ?? [];
    final List instr = widget.recipe['instructions'] ?? [];

    return Scaffold(
      appBar: AppBar(title: Text(widget.recipe['name']?.toString() ?? 'Rezept')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    widget.recipe['name']?.toString() ?? 'Rezept',
                    style: const TextStyle(fontSize: 24, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    widget.recipe['description']?.toString() ?? '',
                    style: TextStyle(color: Colors.grey.shade700),
                  ),
                  const SizedBox(height: 12),
                  Row(children: [
                    _chip(Icons.timer, '${widget.recipe['time'] ?? 20} Min'),
                    const SizedBox(width: 8),
                    _chip(Icons.local_fire_department, (widget.recipe['difficulty'] ?? 'Einfach').toString()),
                  ]),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Zutaten:', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 12),
                  ...ings.map((ingredient) => Padding(
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        child: Row(children: [
                          Container(
                            width: 8,
                            height: 8,
                            decoration: const BoxDecoration(
                              color: Colors.orange,
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(child: Text(ingredient.toString())),
                        ]),
                      )),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Zubereitung:', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 16),
                  ...instr.asMap().entries.map((e) => Padding(
                        padding: const EdgeInsets.only(bottom: 16),
                        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          CircleAvatar(
                              radius: 16,
                              backgroundColor: Colors.orange,
                              child: Text('${e.key + 1}',
                                  style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.bold))),
                          const SizedBox(width: 12),
                          Expanded(child: Text(e.value.toString(), style: const TextStyle(fontSize: 15))),
                        ]),
                      )),
                ],
              ),
            ),
          ),
        ]),
      ),
    );
  }

  Widget _chip(IconData icon, String text) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
            color: Colors.orange.withOpacity(0.1),
            borderRadius: BorderRadius.circular(20)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, size: 16, color: Colors.orange),
          const SizedBox(width: 4),
          Text(text, style: const TextStyle(color: Colors.orange, fontWeight: FontWeight.w500))
        ]),
      );
}