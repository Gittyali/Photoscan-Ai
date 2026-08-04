/// Human-friendly formatting helpers. Kept deliberately simple and offline.
class Formatters {
  Formatters._();

  /// Bytes → "1.2 GB", "512 MB", "48 KB".
  static String bytes(int value) {
    if (value <= 0) return '0 KB';
    const units = ['B', 'KB', 'MB', 'GB', 'TB'];
    double size = value.toDouble();
    int unit = 0;
    while (size >= 1024 && unit < units.length - 1) {
      size /= 1024;
      unit++;
    }
    final bool whole = size == size.roundToDouble();
    final String text = size >= 100 || unit == 0 || whole
        ? size.toStringAsFixed(0)
        : size.toStringAsFixed(1);
    return '$text ${units[unit]}';
  }

  /// Seconds → "about 2 min left", "45 sec left".
  static String remaining(double seconds) {
    if (seconds <= 0 || seconds.isInfinite || seconds.isNaN) {
      return 'Almost done';
    }
    if (seconds < 60) return '${seconds.round()} sec left';
    final int mins = (seconds / 60).round();
    if (mins < 60) return 'About $mins min left';
    final int hours = (mins / 60).floor();
    final int rem = mins % 60;
    return 'About ${hours}h ${rem}m left';
  }

  /// Compact integer with thousands separators: 12345 → "12,345".
  static String count(int value) {
    final String s = value.abs().toString();
    final StringBuffer out = StringBuffer(value < 0 ? '-' : '');
    for (int i = 0; i < s.length; i++) {
      if (i > 0 && (s.length - i) % 3 == 0) out.write(',');
      out.write(s[i]);
    }
    return out.toString();
  }
}
