import 'package:flutter_test/flutter_test.dart';
import 'package:scripe_coach/core/config/app_config.dart';

void main() {
  test('AppConfig reads flavor and base url', () {
    const config = AppConfig(apiBaseUrl: 'https://x/api/v1', flavor: 'dev');
    expect(config.isProd, isFalse);
    expect(config.apiBaseUrl, endsWith('/api/v1'));
  });
}
