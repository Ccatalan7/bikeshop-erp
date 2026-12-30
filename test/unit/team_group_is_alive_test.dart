import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/messaging/models/conversation.dart';
import 'package:vinabike_erp/shared/widgets/quick_team_messages_panel.dart';

void main() {
  final now = DateTime(2027, 1, 4, 11);

  Conversation group({required int daysAgo, int unread = 0}) => Conversation(
        id: 'g',
        type: 'internal',
        channel: 'internal',
        isGroup: true,
        title: 'Tareas del equipo',
        updatedAt: now,
        lastMessageAt: now.subtract(Duration(days: daysAgo)),
        unreadCount: unread,
        participantIds: const ['a', 'b', 'c'],
      );

  test('un grupo callado hace dos meses no ocupa lugar en el panel', () {
    expect(teamGroupIsAlive(group(daysAgo: 3), now), isTrue);
    expect(teamGroupIsAlive(group(daysAgo: 59), now), isTrue);
    expect(teamGroupIsAlive(group(daysAgo: 128), now), isFalse);
  });

  test('uno con algo sin leer siempre está', () {
    expect(teamGroupIsAlive(group(daysAgo: 128, unread: 2), now), isTrue);
  });
}
