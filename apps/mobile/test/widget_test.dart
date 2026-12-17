import 'package:flutter_test/flutter_test.dart';
import 'package:khana_share/core/config/app_env.dart';

void main() {
  test('defaults to demo environment when APP_ENV is not provided', () {
    expect(AppEnv.current, AppEnv.demo);
    expect(AppEnv.isDemo, isTrue);
    expect(AppEnv.demoProjectId, startsWith('demo-'));
  });
}
