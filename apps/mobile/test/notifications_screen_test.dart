import 'package:dira_mobile/core/notifications_controller.dart';
import 'package:dira_mobile/l10n/l10n.dart';
import 'package:dira_mobile/screens/notifications_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

Map<String, dynamic> ticketRow(String id, {bool read = false}) => {
  'id': id,
  'type': 'ticket_status_changed',
  'title': 'server title $id',
  'body': 'server body',
  'data': {
    'ticket_id': 't-$id',
    'ticket_title': 'Leak $id',
    'status': 'in_progress',
  },
  'read_at': read ? '2026-12-13T11:00:00Z' : null,
  'created_at': '2026-12-13T10:00:00Z',
};

Map<String, dynamic> unknownRow(String id) => {
  'id': id,
  'type': 'payment_due',
  'title': 'Payment reminder',
  'body': 'December fee',
  'data': <String, dynamic>{},
  'read_at': null,
  'created_at': '2026-12-13T10:00:00Z',
};

void main() {
  late List<Map<String, dynamic>> rows;
  late List<DateTime> markReadCalls;
  late List<String> openedTickets;

  setUp(() {
    rows = [];
    markReadCalls = [];
    openedTickets = [];
  });

  /// Shows the screen for a signed-in user whose server inbox is [rows].
  Future<NotificationsController> pumpScreen(WidgetTester tester) async {
    final controller = NotificationsController(
      fetch: () async => {
        'notifications': rows,
        'unreadCount': rows.where((r) => r['read_at'] == null).length,
      },
      markRead: (upTo) async {
        markReadCalls.add(upTo);
        return {'unreadCount': 0};
      },
    )..attach('u1');

    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: ChangeNotifierProvider<NotificationsController>.value(
          value: controller,
          child: NotificationsScreen(
            onOpenTicket: (_, ticketId) => openedTickets.add(ticketId),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return controller;
  }

  /// Unmounts the screen, then stops the controller's poll timer (the test
  /// harness fails a test that ends with a live timer).
  Future<void> finish(
    WidgetTester tester,
    NotificationsController controller,
  ) async {
    await tester.pumpWidget(const SizedBox());
    controller.dispose();
  }

  testWidgets('shows the empty state', (tester) async {
    final controller = await pumpScreen(tester);

    expect(find.text('No notifications yet'), findsOneWidget);
    expect(find.text('Updates on your tickets will appear here'), findsOneWidget);
    expect(markReadCalls, isEmpty);

    await finish(tester, controller);
  });

  testWidgets('lists notifications and marks them read on open', (
    tester,
  ) async {
    rows = [ticketRow('n1'), ticketRow('n2', read: true)];
    final controller = await pumpScreen(tester);

    expect(find.text('Ticket update: Leak n1'), findsOneWidget);
    expect(find.text('Ticket update: Leak n2'), findsOneWidget);
    expect(find.text('Status changed to “In progress”'), findsNWidgets(2));
    expect(markReadCalls, [DateTime.parse('2026-12-13T10:00:00Z')]);
    expect(controller.unreadCount, 0);

    await finish(tester, controller);
  });

  testWidgets('keeps a row highlighted for the visit in which it was read', (
    tester,
  ) async {
    rows = [ticketRow('n1'), ticketRow('n2', read: true)];
    final controller = await pumpScreen(tester);

    expect(
      find.byKey(const ValueKey('notification-highlight-n1')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('notification-highlight-n2')),
      findsNothing,
    );

    await finish(tester, controller);
  });

  testWidgets('tapping a ticket notification opens that ticket', (
    tester,
  ) async {
    rows = [ticketRow('n1')];
    final controller = await pumpScreen(tester);

    await tester.tap(find.text('Ticket update: Leak n1'));
    await tester.pumpAndSettle();

    expect(openedTickets, ['t-n1']);

    await finish(tester, controller);
  });

  group('the "new notification" bar', () {
    const bar = SnackBar(
      content: Text('new notification bar'),
      duration: Duration(days: 1),
    );

    testWidgets('is dismissed when a notification is tapped', (tester) async {
      // Otherwise whatever the next screen wants to say (for example "this
      // ticket no longer exists") waits in line behind it.
      rows = [ticketRow('n1')];
      final controller = await pumpScreen(tester);
      ScaffoldMessenger.of(
        tester.element(find.byType(NotificationsScreen)),
      ).showSnackBar(bar);
      await tester.pumpAndSettle();
      expect(find.text('new notification bar'), findsOneWidget);

      await tester.tap(find.text('Ticket update: Leak n1'));
      await tester.pumpAndSettle();

      expect(find.text('new notification bar'), findsNothing);

      await finish(tester, controller);
    });

    testWidgets('is dismissed when the list is opened', (tester) async {
      rows = [ticketRow('n1')];
      final controller = NotificationsController(
        fetch: () async => {'notifications': rows, 'unreadCount': 1},
        markRead: (_) async => {'unreadCount': 0},
      )..attach('u1');

      // As in the app: the provider sits above the navigator, so a pushed
      // screen can reach it.
      await tester.pumpWidget(
        ChangeNotifierProvider<NotificationsController>.value(
          value: controller,
          child: MaterialApp(
            locale: const Locale('en'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Builder(
              builder: (context) => Scaffold(
                body: TextButton(
                  onPressed: () {
                    ScaffoldMessenger.of(context).showSnackBar(bar);
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const NotificationsScreen(),
                      ),
                    );
                  },
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      expect(find.text('Ticket update: Leak n1'), findsOneWidget);
      expect(find.text('new notification bar'), findsNothing);

      await finish(tester, controller);
    });
  });

  testWidgets('tapping a notification without a ticket does nothing', (
    tester,
  ) async {
    rows = [unknownRow('n9')];
    final controller = await pumpScreen(tester);

    // An unknown type is shown with the server's own text.
    expect(find.text('Payment reminder'), findsOneWidget);
    expect(find.text('December fee'), findsOneWidget);

    await tester.tap(find.text('Payment reminder'));
    await tester.pumpAndSettle();

    expect(openedTickets, isEmpty);
    expect(tester.takeException(), isNull);

    await finish(tester, controller);
  });
}
