import 'package:dira_mobile/core/models.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> userJson([Map<String, dynamic> extra = const {}]) => {
  'id': 'u1',
  'phone_number': '+972500000000',
  'role': 'tenant',
  'building_id': 'b1',
  ...extra,
};

void main() {
  group('AppUser.whatsappOptIn', () {
    test('is on when the server has an opt-in time', () {
      final user = AppUser.fromJson(
        userJson({'whatsapp_opt_in_at': '2026-12-01T00:00:00Z'}),
      );

      expect(user.whatsappOptIn, isTrue);
    });

    test('is off when the opt-in time is null', () {
      expect(
        AppUser.fromJson(userJson({'whatsapp_opt_in_at': null})).whatsappOptIn,
        isFalse,
      );
    });

    test('is off when an older server does not send the field', () {
      expect(AppUser.fromJson(userJson()).whatsappOptIn, isFalse);
    });
  });
}
