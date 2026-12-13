import 'package:dira_mobile/core/api_client.dart';
import 'package:dira_mobile/core/session.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> savedUser({String? optInAt}) => {
  'id': 'u1',
  'phone_number': '+972500000000',
  'role': 'tenant',
  'building_id': 'b1',
  'whatsapp_opt_in_at': optInAt,
};

void main() {
  group('SessionController.setWhatsappNotifications', () {
    test('saves the choice and shows the profile the server saved', () async {
      final requests = <(String, Map<String, dynamic>)>[];
      final session = SessionController(
        patch: (path, body) async {
          requests.add((path, body));
          return {'user': savedUser(optInAt: '2026-12-13T10:00:00Z')};
        },
      );
      var notified = 0;
      session.addListener(() => notified++);

      // No second request is made: outside the app there is no server to
      // answer one, so this would throw if the profile were fetched again.
      await session.setWhatsappNotifications(true);

      expect(requests, hasLength(1));
      expect(requests.single.$1, '/api/auth/me');
      expect(requests.single.$2, {'whatsappNotifications': true});
      expect(session.user!.whatsappOptIn, isTrue);
      expect(notified, 1);
    });

    test('turning it off shows it off', () async {
      final session = SessionController(
        patch: (_, _) async => {'user': savedUser()},
      );

      await session.setWhatsappNotifications(false);

      expect(session.user!.whatsappOptIn, isFalse);
    });

    test('a failed save reports the failure and changes nothing', () async {
      final session = SessionController(
        patch: (_, _) async => throw ApiException(500, 'boom'),
      );
      var notified = 0;
      session.addListener(() => notified++);

      await expectLater(
        session.setWhatsappNotifications(true),
        throwsA(isA<ApiException>()),
      );

      expect(session.user, isNull);
      expect(notified, 0);
    });
  });
}
