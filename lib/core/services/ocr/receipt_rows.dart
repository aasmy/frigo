import 'dart:math' as math;
import 'dart:ui';

typedef ReceiptLine = ({String text, Rect box, double slope});

/// A recognizer may emit product names as one block and prices as another.
/// Project the centers onto the receipt's vertical axis, then read across.
String? receiptRows(List<ReceiptLine> lines) {
  if (lines.length < 2 || lines.any((line) => line.box.isEmpty)) return null;
  final slopes = [
    for (final line in lines)
      if (line.box.width > line.box.height * 2) line.slope,
  ]..sort();
  final slope = slopes.isEmpty ? 0.0 : slopes[slopes.length ~/ 2];
  if (!slope.isFinite || slope.abs() > .35) return null;
  double height(ReceiptLine line) => math.max(
    line.box.height * .5,
    line.box.height - slope.abs() * line.box.width,
  );
  double level(ReceiptLine line) =>
      line.box.center.dy - slope * line.box.center.dx;
  final sorted = [...lines]..sort((a, b) => level(a).compareTo(level(b)));
  final rows = <List<ReceiptLine>>[];
  for (final line in sorted) {
    if (rows.isNotEmpty) {
      final row = rows.last;
      final anchor = row.first;
      final tolerance = .55 * math.min(height(anchor), height(line));
      if (level(line) - level(anchor) <= tolerance &&
          row.every((other) => !line.box.overlaps(other.box))) {
        row.add(line);
        continue;
      }
    }
    rows.add([line]);
  }
  for (final row in rows) {
    row.sort((a, b) => a.box.left.compareTo(b.box.left));
  }
  return rows.map((row) => row.map((line) => line.text).join(' ')).join('\n');
}
