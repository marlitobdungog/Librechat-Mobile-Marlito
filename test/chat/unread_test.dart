import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:librechat_mobile/src/chat/chat_api.dart';
import 'package:librechat_mobile/src/chat/chat_hub.dart';
import 'package:librechat_mobile/src/chat/agent_visibility.dart';
import 'package:librechat_mobile/src/chat/unread_tracker.dart';
import 'package:librechat_mobile/src/ui/agent_list_screen.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

import 'fake_chat_server.dart';

void main() {
  late ChatHub hub;

  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    hub = ChatHub(
      ChatApi(
        Dio(BaseOptions(baseUrl: 'https://chat.example.com'))
          ..httpClientAdapter = FakeChatServer(),
      ),
    );
  });

  test(
    'nothing is unread on first run; a newer chat is; opening clears it',
    () async {
      final t = UnreadTracker();
      await hub.refresh();
      t.baseline(hub);
      final latest = hub.latestFor('agent_1')!;
      expect(t.isUnread('agent_1', latest), isFalse);

      final newer = latest.copyWith(
        updatedAt: latest.updatedAt!.add(const Duration(hours: 1)),
      );
      expect(t.isUnread('agent_1', newer), isTrue);
      t.markSeen('agent_1', newer);
      expect(t.isUnread('agent_1', newer), isFalse);
    },
  );

  test('a scheduled run the agent started later shows as unread', () async {
    final t = UnreadTracker();
    await hub.refresh();
    t.baseline(hub);
    final latest = hub.latestFor('agent_1')!;
    // The server bumps the chat's updatedAt when the schedule fires and the
    // agent replies; the hidden instruction does not change that.
    final fired = latest.copyWith(
      title: 'Stretch reminder',
      updatedAt: latest.updatedAt!.add(const Duration(minutes: 5)),
    );
    expect(t.isUnread('agent_1', fired), isTrue);
  });

  test('what you saw is remembered after a restart', () async {
    final first = UnreadTracker();
    await hub.refresh();
    first.baseline(hub);
    final latest = hub.latestFor('agent_1')!;
    final newer = latest.copyWith(
      updatedAt: latest.updatedAt!.add(const Duration(hours: 1)),
    );
    first.markSeen('agent_1', newer);
    await Future<void>.delayed(const Duration(milliseconds: 20));

    final second = UnreadTracker();
    await second.load();
    expect(second.isUnread('agent_1', newer), isFalse);
    expect(
      second.isUnread(
        'agent_1',
        newer.copyWith(
          updatedAt: newer.updatedAt!.add(const Duration(minutes: 5)),
        ),
      ),
      isTrue,
    );
  });

  testWidgets('the list shows a dot only for an agent with something new', (
    tester,
  ) async {
    final tracker = UnreadTracker();
    await tester.runAsync(() => hub.refresh());
    final latest = hub.latestFor('agent_1')!;
    // Last looked an hour before the latest chat.
    tracker.markSeen(
      'agent_1',
      latest.copyWith(
        updatedAt: latest.updatedAt!.subtract(const Duration(hours: 1)),
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: AgentListScreen(
          hub: hub,
          visibility: AgentVisibility(),
          unread: tracker,
          onOpenAgent: (_) {},
          onSignOut: () async {},
        ),
      ),
    );
    await tester.pump();
    expect(find.byKey(const ValueKey('unread-dot')), findsOneWidget);

    tracker.markSeen('agent_1', latest);
    await tester.pump();
    expect(find.byKey(const ValueKey('unread-dot')), findsNothing);
  });
}
