import 'dart:math' as math;

/// Нічна карта зі світлого стилю OpenMapTiles: кожен колір у ключах
/// `*-color` дзеркалимо за світлістю. Тло й будинки стають темними,
/// темні підписи світлими, білі ореоли навколо них темними. Відтінки
/// лишаються, насиченість трохи менша, щоб уночі карта не сліпила.
Object? nightMapStyle(Object? v, {bool inColor = false}) => switch (v) {
  Map<String, dynamic> m => {
    for (final e in m.entries)
      e.key: nightMapStyle(
        e.value,
        inColor: inColor || e.key.endsWith('-color'),
      ),
  },
  List<dynamic> l => [for (final x in l) nightMapStyle(x, inColor: inColor)],
  String s when inColor => nightColor(s) ?? s,
  _ => v,
};

final _hex = RegExp(r'^#([0-9a-fA-F]{3}|[0-9a-fA-F]{6})$');
final _fn = RegExp(r'^(rgba?|hsla?)\(([^)]*)\)$');

/// Колір CSS (`#rgb`, `#rrggbb`, `rgb()`, `rgba()`, `hsl()`, `hsla()`) у
/// нічному варіанті як `hsla(...)`. Не колір — `null`.
String? nightColor(String s) {
  final c = s.trim();
  double r, g, b, a = 1;
  final hex = _hex.firstMatch(c);
  if (hex != null) {
    var h = hex.group(1)!;
    if (h.length == 3) h = h.split('').map((x) => '$x$x').join();
    r = int.parse(h.substring(0, 2), radix: 16) / 255;
    g = int.parse(h.substring(2, 4), radix: 16) / 255;
    b = int.parse(h.substring(4, 6), radix: 16) / 255;
    return _night(_toHsl(r, g, b), a);
  }
  final fn = _fn.firstMatch(c);
  if (fn == null) return null;
  final parts = fn.group(2)!.split(',').map((x) => x.trim()).toList();
  double num(String x) => double.tryParse(x.replaceAll('%', '')) ?? 0;
  if (fn.group(1)!.startsWith('rgb')) {
    if (parts.length < 3) return null;
    r = num(parts[0]) / 255;
    g = num(parts[1]) / 255;
    b = num(parts[2]) / 255;
    if (parts.length > 3) a = num(parts[3]);
    return _night(_toHsl(r, g, b), a);
  }
  if (parts.length < 3) return null;
  if (parts.length > 3) a = num(parts[3]);
  return _night((num(parts[0]), num(parts[1]) / 100, num(parts[2]) / 100), a);
}

(double, double, double) _toHsl(double r, double g, double b) {
  final mx = math.max(r, math.max(g, b));
  final mn = math.min(r, math.min(g, b));
  final l = (mx + mn) / 2;
  if (mx == mn) return (0, 0, l);
  final d = mx - mn;
  final s = l > .5 ? d / (2 - mx - mn) : d / (mx + mn);
  double h;
  if (mx == r) {
    h = (g - b) / d + (g < b ? 6 : 0);
  } else if (mx == g) {
    h = (b - r) / d + 2;
  } else {
    h = (r - g) / d + 4;
  }
  return (h * 60, s, l);
}

String _night((double, double, double) hsl, double a) {
  final (h, s, l) = hsl;
  // Світле стає темним: 0.95 → ~0.12, 0.2 → ~0.75.
  final nl = (0.08 + (1 - l) * 0.8).clamp(0.0, 1.0);
  final ns = s * 0.7;
  String p(double x) => '${(x * 100).toStringAsFixed(1)}%';
  return 'hsla(${h.toStringAsFixed(0)}, ${p(ns)}, ${p(nl)}, $a)';
}
