import 'package:flutter_test/flutter_test.dart';
import 'package:shelms/widgets/format.dart';

void main() {
  test('formatDateTime: day, short month, year, 24 h time', () {
    expect(formatDateTime(DateTime(2026, 11, 3, 9, 5)), '3 Nov 2026, 09:05');
    expect(formatDateTime(DateTime(2026, 1, 18, 14, 30)), '18 Jan 2026, 14:30');
  });
}
