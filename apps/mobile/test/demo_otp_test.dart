import 'package:flutter_test/flutter_test.dart';
import 'package:khana_share/features/auth/data/demo_otp.dart';

void main() {
  test(
    'matches the exact phone verification session and keeps leading zeros',
    () {
      const data = {
        'verificationCodes': [
          {'phoneNumber': 'a', 'sessionInfo': 'old', 'code': '333333'},
          {'phoneNumber': 'a', 'sessionInfo': 'new', 'code': '001234'},
          {'phoneNumber': 'a', 'sessionInfo': 'other', 'code': '555555'},
        ],
      };
      expect(matchDemoCode(data, 'a', 'new'), '001234');
      expect(matchDemoCode(data, 'b', 'new'), isNull);
      expect(matchDemoCode(data, 'a', 'missing'), isNull);
      expect(matchDemoCode(null, 'a', 'new'), isNull);
    },
  );
}
