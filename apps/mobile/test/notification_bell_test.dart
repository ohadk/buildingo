import 'package:dira_mobile/l10n/l10n.dart';
import 'package:dira_mobile/widgets/notification_bell.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Future<void> pumpBell(
    WidgetTester tester, {
    required int unreadCount,
    VoidCallback? onPressed,
  }) => tester.pumpWidget(
    MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
        body: NotificationBell(
          unreadCount: unreadCount,
          onPressed: onPressed ?? () {},
        ),
      ),
    ),
  );

  Badge badge(WidgetTester tester) => tester.widget<Badge>(find.byType(Badge));

  testWidgets('hides the badge when nothing is unread', (tester) async {
    await pumpBell(tester, unreadCount: 0);

    expect(badge(tester).isLabelVisible, isFalse);
    expect(find.byIcon(Icons.notifications_none_rounded), findsOneWidget);
  });

  testWidgets('shows the unread count', (tester) async {
    await pumpBell(tester, unreadCount: 3);

    expect(badge(tester).isLabelVisible, isTrue);
    expect(find.text('3'), findsOneWidget);
  });

  testWidgets('caps the badge at 99+', (tester) async {
    await pumpBell(tester, unreadCount: 120);

    expect(find.text('99+'), findsOneWidget);
  });

  testWidgets('calls back when tapped', (tester) async {
    var taps = 0;
    await pumpBell(tester, unreadCount: 1, onPressed: () => taps++);

    await tester.tap(find.byType(NotificationBell));

    expect(taps, 1);
  });

  testWidgets('names itself for screen readers', (tester) async {
    await pumpBell(tester, unreadCount: 0);

    expect(find.byTooltip('Notifications'), findsOneWidget);
  });

  test('notificationBadgeLabel', () {
    expect(notificationBadgeLabel(-1), '');
    expect(notificationBadgeLabel(0), '');
    expect(notificationBadgeLabel(1), '1');
    expect(notificationBadgeLabel(99), '99');
    expect(notificationBadgeLabel(100), '99+');
  });
}
