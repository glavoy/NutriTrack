double? parseFlexibleDouble(String value) {
  final normalized = value.trim().replaceAll(',', '');
  if (normalized.isEmpty) return null;

  final parsed = double.tryParse(normalized);
  if (parsed != null) return parsed;

  final mixedNumberMatch = RegExp(
    r'^([+-]?\d+(?:\.\d+)?)\s+(\d+(?:\.\d+)?)/(\d+(?:\.\d+)?)$',
  ).firstMatch(normalized);
  if (mixedNumberMatch != null) {
    final whole = double.parse(mixedNumberMatch.group(1)!);
    final numerator = double.parse(mixedNumberMatch.group(2)!);
    final denominator = double.parse(mixedNumberMatch.group(3)!);
    if (denominator == 0) return null;
    return whole + (whole.isNegative ? -1 : 1) * numerator / denominator;
  }

  final fractionMatch = RegExp(
    r'^([+-]?\d+(?:\.\d+)?)/(\d+(?:\.\d+)?)$',
  ).firstMatch(normalized);
  if (fractionMatch != null) {
    final numerator = double.parse(fractionMatch.group(1)!);
    final denominator = double.parse(fractionMatch.group(2)!);
    if (denominator == 0) return null;
    return numerator / denominator;
  }

  return null;
}
