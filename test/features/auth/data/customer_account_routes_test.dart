import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Coach auth sources cannot reuse the retired customer prefix', () {
    final retired = RegExp(r'/auth/user(?:/|$)', caseSensitive: false);
    final stale = Directory('lib')
        .listSync(recursive: true, followLinks: false)
        .whereType<File>()
        .where((file) => file.path.endsWith('.dart'))
        .where((file) => retired.hasMatch(file.readAsStringSync()))
        .map((file) => file.path)
        .toList();
    expect(stale, isEmpty, reason: 'Use the customer-account route family');
  });
}
