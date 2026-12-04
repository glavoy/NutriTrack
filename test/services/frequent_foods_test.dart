import 'package:flutter_test/flutter_test.dart';
import 'package:nutrition_tracker/services/sync_service.dart';

void main() {
  group('rankByFrequency', () {
    test('orders ids by how often they occur', () {
      expect(
        rankByFrequency(['milk', 'eggs', 'milk', 'toast', 'milk', 'eggs']),
        ['milk', 'eggs', 'toast'],
      );
    });

    test('keeps first-seen order for ties', () {
      expect(rankByFrequency(['b', 'a', 'c', 'a', 'b']), ['b', 'a', 'c']);
    });

    test('returns empty for no history', () {
      expect(rankByFrequency(const []), isEmpty);
    });
  });
}
