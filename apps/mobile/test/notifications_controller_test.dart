import 'dart:async';

import 'package:dira_mobile/core/models.dart';
import 'package:dira_mobile/core/notifications_controller.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> row(
  String id, {
  bool read = false,
  String createdAt = '2026-12-13T10:00:00Z',
}) => {
  'id': id,
  'type': 'ticket_status_changed',
  'title': 'כותרת $id',
  'body': 'גוף',
  'data': {'ticket_id': 't-$id'},
  'read_at': read ? '2026-12-13T11:00:00Z' : null,
  'created_at': createdAt,
};

Map<String, dynamic> payload(List<Map<String, dynamic>> rows, {int? unread}) => {
  'notifications': rows,
  'unreadCount': unread ?? rows.where((r) => r['read_at'] == null).length,
};

/// Stands in for the two API calls; counts calls and lets a test script answers.
class FakeInbox {
  int fetchCalls = 0;
  /// The "up to" time of each mark-read call.
  final List<DateTime> markReadCalls = [];
  Future<Map<String, dynamic>> Function() onFetch = () async => payload([]);
  Future<Map<String, dynamic>> Function(DateTime upTo) onMarkRead =
      (_) async => {'unreadCount': 0};

  Future<Map<String, dynamic>> fetch() {
    fetchCalls++;
    return onFetch();
  }

  Future<Map<String, dynamic>> markRead(DateTime upTo) {
    markReadCalls.add(upTo);
    return onMarkRead(upTo);
  }

  NotificationsController controller() =>
      NotificationsController(fetch: fetch, markRead: markRead);
}

List<String> idsOf(NotificationsController c) =>
    c.items.map((n) => n.id).toList();

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late FakeInbox inbox;
  late NotificationsController controller;

  setUp(() {
    inbox = FakeInbox();
    controller = inbox.controller();
  });

  tearDown(() => controller.dispose());

  /// Attaches and waits for the first load.
  Future<void> attachAndLoad(List<Map<String, dynamic>> rows) async {
    inbox.onFetch = () async => payload(rows);
    controller.attach('u1');
    await pumpEventQueue();
  }

  group('refresh', () {
    test('fills the list and the unread count on attach', () async {
      await attachAndLoad([row('n2'), row('n1', read: true)]);

      expect(idsOf(controller), ['n2', 'n1']);
      expect(controller.unreadCount, 1);
    });

    test('tells listeners when the list changes', () async {
      var notified = 0;
      controller.addListener(() => notified++);

      await attachAndLoad([row('n1')]);

      expect(notified, greaterThan(0));
    });

    test('a failed refresh keeps the last known state', () async {
      await attachAndLoad([row('n2'), row('n1', read: true)]);
      inbox.onFetch = () async => throw Exception('offline');

      await controller.refresh();

      expect(idsOf(controller), ['n2', 'n1']);
      expect(controller.unreadCount, 1);
    });

    test('a refresh requested during a load waits for that load', () async {
      final pending = Completer<Map<String, dynamic>>();
      inbox.onFetch = () => pending.future;
      controller.attach('u1');

      var done = false;
      final second = controller.refresh().then((_) => done = true);
      await pumpEventQueue();
      expect(done, isFalse, reason: 'must not report done before the data is in');
      expect(inbox.fetchCalls, 1, reason: 'joins the running load, no second request');

      pending.complete(payload([row('n1')]));
      await second;

      expect(idsOf(controller), ['n1']);
    });

    test('loads again after a load has finished', () async {
      await attachAndLoad([row('n1')]);

      inbox.onFetch = () async => payload([row('n2'), row('n1')]);
      await controller.refresh();

      expect(inbox.fetchCalls, 2);
      expect(idsOf(controller), ['n2', 'n1']);
    });

    test('does nothing while no one is signed in', () async {
      await controller.refresh();

      expect(inbox.fetchCalls, 0);
    });

    test('attaching the same person again does not reload', () async {
      await attachAndLoad([row('n1')]);

      controller.attach('u1');
      await pumpEventQueue();

      expect(inbox.fetchCalls, 1);
    });
  });

  group('markAllRead', () {
    test('marks everything read and clears the count', () async {
      await attachAndLoad([row('n2'), row('n1')]);

      await controller.markAllRead();

      expect(inbox.markReadCalls, hasLength(1));
      expect(controller.unreadCount, 0);
      expect(controller.items.every((n) => !n.isUnread), isTrue);
    });

    test('asks the server to mark only up to the newest one shown', () async {
      await attachAndLoad([
        row('n2', createdAt: '2026-12-13T12:30:00.123456Z'),
        row('n1', createdAt: '2026-12-13T09:00:00Z'),
      ]);

      await controller.markAllRead();

      expect(inbox.markReadCalls, [
        DateTime.parse('2026-12-13T12:30:00.123456Z'),
      ]);
    });

    test('one that arrives while marking stays unread', () async {
      await attachAndLoad([row('n1', createdAt: '2026-12-13T09:00:00Z')]);
      // While the mark-read call is on its way, a poll brings a newer row.
      inbox.onMarkRead = (_) async {
        inbox.onFetch = () async => payload([
          row('n2', createdAt: '2026-12-13T09:00:05Z'),
          row('n1', createdAt: '2026-12-13T09:00:00Z'),
        ]);
        await controller.refresh();
        return {'unreadCount': 1};
      };

      await controller.markAllRead();

      final byId = {for (final n in controller.items) n.id: n};
      expect(byId['n1']!.isUnread, isFalse);
      expect(byId['n2']!.isUnread, isTrue, reason: 'never shown as read');
      expect(controller.unreadCount, 1);
    });

    test('a failed call keeps the state', () async {
      await attachAndLoad([row('n1')]);
      inbox.onMarkRead = (_) async => throw Exception('offline');

      await controller.markAllRead();

      expect(controller.unreadCount, 1);
      expect(controller.items.single.isUnread, isTrue);
    });

    test('skips the call when nothing is unread', () async {
      await attachAndLoad([row('n1', read: true)]);

      await controller.markAllRead();

      expect(inbox.markReadCalls, isEmpty);
    });
  });

  group('changing who is signed in', () {
    test('sign-out clears the list', () async {
      await attachAndLoad([row('n1')]);

      controller.attach(null);

      expect(controller.items, isEmpty);
      expect(controller.unreadCount, 0);
    });

    test('sign-out drops an answer that arrives afterwards', () async {
      final pending = Completer<Map<String, dynamic>>();
      inbox.onFetch = () => pending.future;
      controller.attach('u1');

      controller.attach(null);
      pending.complete(payload([row('a1'), row('a2')]));
      await pumpEventQueue();

      expect(controller.items, isEmpty);
      expect(controller.unreadCount, 0);
    });

    test("the previous person's late answer never reaches the next person",
        () async {
      final first = Completer<Map<String, dynamic>>();
      var call = 0;
      inbox.onFetch = () =>
          ++call == 1 ? first.future : Future.value(payload([row('b1')]));

      controller.attach('u1');
      controller.attach('u2');
      await pumpEventQueue();
      expect(idsOf(controller), ['b1']);

      first.complete(payload([row('a1'), row('a2')]));
      await pumpEventQueue();

      expect(idsOf(controller), ['b1']);
      expect(controller.unreadCount, 1);
    });
  });

  group('polling', () {
    testWidgets('reloads every 20 seconds', (tester) async {
      final inbox = FakeInbox();
      final controller = inbox.controller();

      controller.attach('u1');
      await tester.pump();
      expect(inbox.fetchCalls, 1);

      await tester.pump(const Duration(seconds: 19));
      expect(inbox.fetchCalls, 1);

      await tester.pump(const Duration(seconds: 1));
      expect(inbox.fetchCalls, 2);

      // In the body, not a tearDown: the harness checks for live timers first.
      controller.dispose();
    });

    testWidgets('pauses in the background and reloads on return', (
      tester,
    ) async {
      final inbox = FakeInbox();
      final controller = inbox.controller();

      controller.attach('u1');
      await tester.pump();
      expect(inbox.fetchCalls, 1);

      controller.didChangeAppLifecycleState(AppLifecycleState.paused);
      await tester.pump(const Duration(seconds: 40));
      expect(inbox.fetchCalls, 1);

      controller.didChangeAppLifecycleState(AppLifecycleState.resumed);
      await tester.pump();
      expect(inbox.fetchCalls, 2);

      await tester.pump(const Duration(seconds: 20));
      expect(inbox.fetchCalls, 3);

      controller.dispose();
    });

    testWidgets('stops when signed out', (tester) async {
      final inbox = FakeInbox();
      final controller = inbox.controller();

      controller.attach('u1');
      await tester.pump();
      controller.attach(null);

      await tester.pump(const Duration(seconds: 60));
      expect(inbox.fetchCalls, 1);

      controller.dispose();
    });
  });

  group('arrivals', () {
    late List<String> arrived;
    late StreamSubscription<AppNotification> sub;

    setUp(() {
      arrived = [];
      sub = controller.arrivals.listen((n) => arrived.add(n.id));
    });

    tearDown(() => sub.cancel());

    Future<void> load(List<Map<String, dynamic>> rows) async {
      inbox.onFetch = () async => payload(rows);
      await controller.refresh();
      await pumpEventQueue();
    }

    test('the first load is the baseline and announces nothing', () async {
      await attachAndLoad([row('n1')]);

      expect(arrived, isEmpty);
    });

    test('announces a new unread notification once', () async {
      await attachAndLoad([row('n1')]);

      await load([row('n2'), row('n1')]);
      await load([row('n2'), row('n1')]);

      expect(arrived, ['n2']);
    });

    test('announces only the newest when several arrive together', () async {
      await attachAndLoad([row('n1')]);

      await load([row('n4'), row('n3'), row('n1')]);

      expect(arrived, ['n4']);
    });

    test('stays quiet for a new notification that is already read', () async {
      await attachAndLoad([row('n1')]);

      await load([row('n2', read: true), row('n1')]);

      expect(arrived, isEmpty);
    });

    test('a failed first load does not turn the next one into arrivals',
        () async {
      inbox.onFetch = () async => throw Exception('offline');
      controller.attach('u1');
      await pumpEventQueue();

      await load([row('n1')]);

      expect(arrived, isEmpty);
    });
  });

  group('notificationsUserId', () {
    AppUser user({String? buildingId}) => AppUser.fromJson({
      'id': 'u1',
      'phone_number': '+972500000000',
      'role': 'tenant',
      'building_id': buildingId,
    });

    test('is the user id for a member of a building', () {
      expect(
        notificationsUserId(user: user(buildingId: 'b1'), blockedReason: null),
        'u1',
      );
    });

    test('is null when access is blocked', () {
      expect(
        notificationsUserId(
          user: user(buildingId: 'b1'),
          blockedReason: 'trial_expired',
        ),
        isNull,
      );
    });

    test('is null without a building', () {
      expect(notificationsUserId(user: user(), blockedReason: null), isNull);
    });

    test('is null when signed out', () {
      expect(notificationsUserId(user: null, blockedReason: null), isNull);
    });
  });
}
