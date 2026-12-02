// Basic widget test for ChefMate.
//
// ChefMateApp itself needs Firebase (AuthGate uses FirebaseAuth), which is not
// available in plain widget tests, so this test renders a screen that does not
// depend on Firebase.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:chefkitchen/main.dart';

void main() {
  testWidgets('Shopping list screen shows title and placeholder',
      (WidgetTester tester) async {
    await tester.pumpWidget(const MaterialApp(home: ShoppingListScreen()));

    expect(find.text('Einkaufsliste'), findsOneWidget);
    expect(find.text('Einkaufsliste – bald verfügbar'), findsOneWidget);
    expect(find.byIcon(Icons.shopping_cart), findsOneWidget);
  });
}
