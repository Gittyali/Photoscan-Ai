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

  /// Seconds → "00:47", "12:03", "1:23:45". Used for video durations.
  static String duration(double seconds) {
    if (seconds.isNaN || seconds.isInfinite || seconds < 0) seconds = 0;
    final int total = seconds.round();
    final int h = total ~/ 3600;
    final int m = (total % 3600) ~/ 60;
    final int s = total % 60;
    String two(int v) => v.toString().padLeft(2, '0');
    if (h > 0) return '$h:${two(m)}:${two(s)}';
    return '${two(m)}:${two(s)}';
  }

  /// Pixel height → a friendly quality label: 1080 → "1080p", 2160 → "4K".
  static String resolutionLabel(int height) {
    if (height <= 0) return '—';
    const tiers = [
      [2160, 0], // 0 => "4K"
      [1440, 1440],
      [1080, 1080],
      [720, 720],
      [480, 480],
      [360, 360],
    ];
    for (final t in tiers) {
      if (height >= t[0]) return t[1] == 0 ? '4K' : '${t[1]}p';
    }
    return '${height}p';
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
