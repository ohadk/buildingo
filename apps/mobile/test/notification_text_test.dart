import 'package:dira_mobile/core/models.dart';
import 'package:dira_mobile/core/notification_text.dart';
import 'package:dira_mobile/l10n/l10n.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

final en = lookupAppLocalizations(const Locale('en'));
final he = lookupAppLocalizations(const Locale('he'));

AppNotification notification({
  String type = 'ticket_status_changed',
  Map<String, dynamic>? data,
}) => AppNotification.fromJson({
  'id': 'n1',
  'type': type,
  'title': 'כותרת מהשרת',
  'body': 'גוף מהשרת',
  'data': ?data,
  'read_at': null,
  'created_at': '2026-12-13T10:00:00Z',
});

void main() {
  group('notificationText', () {
    test('builds a ticket status update in English', () {
      final text = notificationText(
        en,
        notification(
          data: {
            'ticket_id': 't1',
            'ticket_title': 'Leak in the garage',
            'status': 'in_progress',
          },
        ),
      );

      expect(text.title, 'Ticket update: Leak in the garage');
      expect(text.body, 'Status changed to “In progress”');
    });

    test('builds a ticket status update in Hebrew', () {
      final text = notificationText(
        he,
        notification(
          data: {
            'ticket_id': 't1',
            'ticket_title': 'נזילה בחניון',
            'status': 'in_progress',
          },
        ),
      );

      expect(text.title, 'עדכון בקריאה: נזילה בחניון');
      expect(text.body, 'הסטטוס עודכן ל״בטיפול״');
    });

    test('shows the server text for a type this app does not know', () {
      final text = notificationText(
        en,
        notification(type: 'payment_due', data: {'payment_id': 'p1'}),
      );

      expect(text.title, 'כותרת מהשרת');
      expect(text.body, 'גוף מהשרת');
    });

    test('shows the server text when a known type lacks its details', () {
      final text = notificationText(en, notification());

      expect(text.title, 'כותרת מהשרת');
      expect(text.body, 'גוף מהשרת');
    });
  });

  group('ticketStatusLabel', () {
    test('uses the labels the ticket screens use', () {
      expect(ticketStatusLabel(en, 'open'), en.statusOpen);
      expect(ticketStatusLabel(en, 'in_progress'), 'In progress');
      expect(ticketStatusLabel(en, 'approved'), 'In progress');
      expect(ticketStatusLabel(en, 'resolved'), en.statusResolved);
      expect(ticketStatusLabel(en, 'rejected'), 'Rejected');
    });

    test('falls back to the raw value for an unknown status', () {
      expect(ticketStatusLabel(en, 'weird'), 'weird');
    });
  });

  group('relativeTimeLabel', () {
    final now = DateTime(2026, 12, 13, 12);
    String ago(Duration d) => relativeTimeLabel(en, now.subtract(d), now: now);

    test('is "just now" under a minute', () {
      expect(ago(const Duration(seconds: 30)), 'Just now');
    });

    test('is "just now" for a time slightly in the future', () {
      expect(ago(const Duration(minutes: -2)), 'Just now');
    });

    test('counts minutes under an hour', () {
      expect(ago(const Duration(minutes: 5)), '5 min ago');
      expect(ago(const Duration(minutes: 59)), '59 min ago');
    });

    test('counts hours under a day', () {
      expect(ago(const Duration(hours: 3)), '3 h ago');
      expect(ago(const Duration(hours: 23)), '23 h ago');
    });

    test('is "yesterday" between one and two days', () {
      expect(ago(const Duration(hours: 30)), en.dateYesterday);
    });

    test('counts days from two days on', () {
      expect(ago(const Duration(days: 3)), en.daysAgo('3'));
    });
  });
}
