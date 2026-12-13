import 'package:dira_mobile/core/models.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> ticketPayload({Object? readAt}) => {
  'id': 'n1',
  'type': 'ticket_status_changed',
  'title': 'עדכון בקריאה: נזילה בחניון',
  'body': 'הסטטוס עודכן ל״בטיפול״',
  'data': {
    'ticket_id': 't1',
    'ticket_title': 'נזילה בחניון',
    'status': 'in_progress',
  },
  'read_at': readAt,
  'created_at': '2026-12-13T10:00:00Z',
};

void main() {
  test('parses a ticket status notification', () {
    final n = AppNotification.fromJson(ticketPayload());

    expect(n.id, 'n1');
    expect(n.type, 'ticket_status_changed');
    expect(n.title, 'עדכון בקריאה: נזילה בחניון');
    expect(n.body, 'הסטטוס עודכן ל״בטיפול״');
    expect(n.isUnread, isTrue);
    expect(n.ticketId, 't1');
    expect(n.ticketTitle, 'נזילה בחניון');
    expect(n.ticketStatus, 'in_progress');
    expect(n.createdAt, DateTime.parse('2026-12-13T10:00:00Z'));
  });

  test('keeps the server text of a type this app version does not know', () {
    final n = AppNotification.fromJson({
      'id': 'n2',
      'type': 'payment_due',
      'title': 'תשלום ממתין',
      'body': 'ועד הבית לחודש דצמבר',
      'data': {'payment_id': 'p1'},
      'read_at': null,
      'created_at': '2026-12-13T10:00:00Z',
    });

    expect(n.type, 'payment_due');
    expect(n.title, 'תשלום ממתין');
    expect(n.body, 'ועד הבית לחודש דצמבר');
    expect(n.ticketId, isNull);
  });

  test('treats missing data as empty', () {
    final payload = ticketPayload()..remove('data');
    final n = AppNotification.fromJson(payload);

    expect(n.data, isEmpty);
    expect(n.ticketId, isNull);
    expect(n.ticketTitle, isNull);
    expect(n.ticketStatus, isNull);
  });

  test('treats data of the wrong shape as empty', () {
    final payload = ticketPayload()..['data'] = ['not', 'a', 'map'];
    final n = AppNotification.fromJson(payload);

    expect(n.data, isEmpty);
    expect(n.ticketId, isNull);
  });

  test('an empty ticket id is no ticket id', () {
    final payload = ticketPayload()..['data'] = {'ticket_id': ''};

    expect(AppNotification.fromJson(payload).ticketId, isNull);
  });

  test('falls back to empty text when title or body is missing', () {
    final payload = ticketPayload()
      ..remove('title')
      ..remove('body');
    final n = AppNotification.fromJson(payload);

    expect(n.title, '');
    expect(n.body, '');
  });

  test('is read once read_at is set', () {
    final n = AppNotification.fromJson(
      ticketPayload(readAt: '2026-12-13T11:00:00Z'),
    );

    expect(n.isUnread, isFalse);
    expect(n.readAt, DateTime.parse('2026-12-13T11:00:00Z'));
  });

  test('markedRead stamps an unread notification and keeps the rest', () {
    final at = DateTime.parse('2026-12-13T12:00:00Z');
    final read = AppNotification.fromJson(ticketPayload()).markedRead(at);

    expect(read.isUnread, isFalse);
    expect(read.readAt, at);
    expect(read.id, 'n1');
    expect(read.ticketId, 't1');
  });

  test('markedRead keeps the original time of one already read', () {
    final first = DateTime.parse('2026-12-13T11:00:00Z');
    final n = AppNotification.fromJson(
      ticketPayload(readAt: '2026-12-13T11:00:00Z'),
    );

    expect(n.markedRead(DateTime.parse('2026-12-13T12:00:00Z')).readAt, first);
  });
}
