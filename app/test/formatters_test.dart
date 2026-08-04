import 'package:flutter_test/flutter_test.dart';
import 'package:photopilot_ai/core/utils/formatters.dart';

void main() {
  group('Formatters.bytes', () {
    test('formats across units', () {
      expect(Formatters.bytes(0), '0 KB');
      expect(Formatters.bytes(512), '512 B');
      expect(Formatters.bytes(1024), '1 KB');
      expect(Formatters.bytes(1536), '1.5 KB');
      expect(Formatters.bytes(1024 * 1024), '1 MB');
      expect(Formatters.bytes(3 * 1024 * 1024 * 1024), '3 GB');
    });
  });

  group('Formatters.count', () {
    test('adds thousands separators', () {
      expect(Formatters.count(0), '0');
      expect(Formatters.count(999), '999');
      expect(Formatters.count(1000), '1,000');
      expect(Formatters.count(12345), '12,345');
      expect(Formatters.count(1234567), '1,234,567');
    });
  });

  group('Formatters.remaining', () {
    test('reads naturally', () {
      expect(Formatters.remaining(0), 'Almost done');
      expect(Formatters.remaining(30), '30 sec left');
      expect(Formatters.remaining(120), 'About 2 min left');
      expect(Formatters.remaining(3 * 3600 + 5 * 60), contains('h'));
    });

    test('handles non-finite input safely', () {
      expect(Formatters.remaining(double.infinity), 'Almost done');
      expect(Formatters.remaining(double.nan), 'Almost done');
    });
  });
}
