import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:halal_traceability_app/widgets/forgot_password_sheet.dart';

void main() {
  testWidgets('forgot password validates email beside the field',
      (tester) async {
    var submitCount = 0;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ForgotPasswordSheet(
            initialEmail: '',
            onSubmit: (email) async {
              submitCount += 1;
              return const PasswordResetResult(
                success: true,
                message: 'Reset sent.',
              );
            },
          ),
        ),
      ),
    );

    await tester.enterText(find.byType(TextFormField), 'not-an-email');
    await tester.tap(find.text('Send reset link'));
    await tester.pump();

    expect(find.text('Enter a valid email address.'), findsOneWidget);
    expect(submitCount, 0);
  });

  testWidgets('forgot password shows an explicit success state',
      (tester) async {
    String? submittedEmail;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ForgotPasswordSheet(
            initialEmail: 'ali@processor.com',
            onSubmit: (email) async {
              submittedEmail = email;
              return const PasswordResetResult(
                success: true,
                message: 'If this email exists, a reset link has been sent.',
              );
            },
          ),
        ),
      ),
    );

    await tester.tap(find.text('Send reset link'));
    await tester.pumpAndSettle();

    expect(submittedEmail, 'ali@processor.com');
    expect(find.text('Check your inbox'), findsOneWidget);
    expect(find.text('ali@processor.com'), findsOneWidget);
    expect(find.text('Return to sign in'), findsOneWidget);
  });
}
