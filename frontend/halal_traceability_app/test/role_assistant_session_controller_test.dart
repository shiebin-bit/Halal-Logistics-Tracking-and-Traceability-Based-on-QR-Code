import 'package:flutter_test/flutter_test.dart';
import 'package:halal_traceability_app/services/role_assistant_session_controller.dart';

void main() {
  setUp(RoleAssistantSessionController.clearAll);
  tearDown(RoleAssistantSessionController.clearAll);

  test('reuses one in-memory conversation for the same authenticated role', () {
    final first = RoleAssistantSessionController.forRole('processor');
    final second = RoleAssistantSessionController.forRole('processor');
    final logistics = RoleAssistantSessionController.forRole('logistics');

    expect(identical(first, second), isTrue);
    expect(identical(first, logistics), isFalse);
  });

  test('keeps conversation while the screen changes and resets on new chat',
      () {
    final session = RoleAssistantSessionController.forRole('processor');

    session.prepare('processor.inventory');
    final inventoryWelcome = session.messages.single.content;
    session.prepare('processor.reports');

    expect(session.messages, hasLength(1));
    expect(session.messages.single.content, inventoryWelcome);

    session.newChat('processor.create_batch');

    expect(session.messages, hasLength(1));
    expect(session.messages.single.content, contains('batch fields'));
  });

  test('clearAll discards the session when the user logs out', () {
    final first = RoleAssistantSessionController.forRole('retailer')
      ..prepare('retailer.incoming');

    RoleAssistantSessionController.clearAll();
    final next = RoleAssistantSessionController.forRole('retailer');

    expect(identical(first, next), isFalse);
    expect(next.messages, isEmpty);
  });
}
