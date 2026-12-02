// lib/services/recipe_repository.dart
// Firebase-backed repository for saving/loading recipes per user.

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

class RecipeRepository {
  RecipeRepository._();
  static final RecipeRepository instance = RecipeRepository._();

  FirebaseFirestore get _db => FirebaseFirestore.instance;
  FirebaseAuth get _auth => FirebaseAuth.instance;

  String get _uid {
    final u = _auth.currentUser;
    if (u == null) {
      throw StateError('Not authenticated');
    }
    return u.uid;
  }

  CollectionReference<Map<String, dynamic>> _col() =>
      _db.collection('users').doc(_uid).collection('recipes');

  /// Live stream of saved recipes (latest first).
  Stream<List<Map<String, dynamic>>> watchSavedRecipes() {
    return _col()
        .orderBy('savedAt', descending: true)
        .snapshots()
        .map((snap) => snap.docs
            .map((d) => {
                  'id': d.id,
                  ...d.data(),
                })
            .toList());
  }

  /// Create or update recipe. Returns the document id.
  Future<String> saveRecipe(Map<String, dynamic> recipe) async {
    final now = FieldValue.serverTimestamp();
    final payload = <String, dynamic>{
      'name': (recipe['name'] ?? '').toString(),
      'description': (recipe['description'] ?? '').toString(),
      'time': (recipe['time'] is int)
          ? recipe['time']
          : int.tryParse('${recipe['time'] ?? 0}') ?? 0,
      'difficulty': (recipe['difficulty'] ?? 'Einfach').toString(),
      'method': (recipe['method'] ?? '').toString(),
      'ingredients': (recipe['ingredients'] as List?)
              ?.map((e) => e.toString())
              .toList() ??
          <String>[],
      'instructions': (recipe['instructions'] as List?)
              ?.map((e) => e.toString())
              .toList() ??
          <String>[],
      'source': recipe['source'] ?? 'app',
      'savedAt': now,
    };

    final id = recipe['id']?.toString();
    if (id != null && id.isNotEmpty) {
      await _col().doc(id).set(payload, SetOptions(merge: true));
      return id;
    }
    final ref = await _col().add(payload);
    return ref.id;
  }

  Future<void> deleteRecipe(String id) async {
    await _col().doc(id).delete();
  }

  Future<void> clearAll() async {
    final batch = _db.batch();
    final docs = await _col().get();
    for (final d in docs.docs) {
      batch.delete(d.reference);
    }
    await batch.commit();
  }
}
