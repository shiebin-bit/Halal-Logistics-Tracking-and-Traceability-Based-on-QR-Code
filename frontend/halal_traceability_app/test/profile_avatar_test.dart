import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:halal_traceability_app/widgets/profile_avatar.dart';

void main() {
  testWidgets('profile avatar falls back when the image cannot be decoded',
      (tester) async {
    final semantics = tester.ensureSemantics();

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ProfileAvatar(
            displayName: 'Ali Processor',
            accentColor: Colors.green,
            imageProvider: MemoryImage(Uint8List.fromList(const [0, 1, 2])),
          ),
        ),
      ),
    );

    await tester.pumpAndSettle();

    expect(find.text('AP'), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('Profile photo for Ali Processor')),
        findsOneWidget);
    semantics.dispose();
  });
}
