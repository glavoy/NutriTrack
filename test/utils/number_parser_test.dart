import 'package:flutter_test/flutter_test.dart';
import 'package:nutrition_tracker/utils/number_parser.dart';

void main() {
  group('parseFlexibleDouble', () {
    test('parses plain numbers', () {
      expect(parseFlexibleDouble('1'), 1);
      expect(parseFlexibleDouble('2.5'), 2.5);
      expect(parseFlexibleDouble('1,250.75'), 1250.75);
    });

    test('parses fractions', () {
      expect(parseFlexibleDouble('1/2'), 0.5);
      expect(parseFlexibleDouble('3/4'), 0.75);
      expect(parseFlexibleDouble('-1/4'), -0.25);
    });

    test('parses mixed numbers', () {
      expect(parseFlexibleDouble('1 1/2'), 1.5);
      expect(parseFlexibleDouble('-1 1/2'), -1.5);
    });

    test('rejects invalid input', () {
      expect(parseFlexibleDouble(''), isNull);
      expect(parseFlexibleDouble('abc'), isNull);
      expect(parseFlexibleDouble('1/0'), isNull);
    });
  });
}
