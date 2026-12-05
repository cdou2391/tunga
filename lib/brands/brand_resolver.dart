import 'brands.dart';

/// Finds brands, all on the phone: nothing is ever sent anywhere. Lookups are
/// built once, and what a counterparty resolves to is remembered.
class BrandResolver {
  BrandResolver._();

  static final Map<String, Brand> _byId = {
    for (final brand in brands) brand.id: brand,
  };

  static final Map<String, Brand> _byName = {
    for (final brand in brands) brand.name: brand,
  };

  /// Every alias of a brand offered for planned payments, longest first, so
  /// `youtube music` wins over `youtube`.
  static final List<(String, Brand)> _plannedAliases = [
    for (final brand in brands)
      if (brand.types.isNotEmpty)
        for (final alias in brand.names) (alias, brand),
  ]..sort((x, y) => y.$1.length.compareTo(x.$1.length));

  static final Map<String, Brand?> _counterparties = {};

  /// A brand by its stored id; null for one this version doesn't know.
  static Brand? byId(String? id) => id == null ? null : _byId[id];

  /// A provider by the exact name accounts store, such as `Bank of Kigali`.
  static Brand? provider(String? name) => name == null ? null : _byName[name];

  /// The brand a plan's [title] names, if any: whole words, in any case, with
  /// anything else around them, so `Netflix premium` and `My Netflix` are both
  /// Netflix. Only brands offered for planned payments.
  static Brand? forTitle(String title) {
    final words = ' ${plainName(title)} ';
    for (final (alias, brand) in _plannedAliases) {
      if (words.contains(' $alias ')) return brand;
    }
    return null;
  }

  /// The brand a transaction's counterparty is, matched carefully: the whole
  /// name, or the name followed by more words, such as `WASAC Ltd`. Banks and
  /// wallets are left out, since money passing through one doesn't make it
  /// the merchant, and so are aliases too short to be sure of.
  static Brand? forCounterparty(String? name) {
    if (name == null) return null;
    final plain = plainName(name);
    if (plain.isEmpty) return null;
    return _counterparties.putIfAbsent(plain, () {
      for (final (alias, brand) in _plannedAliases) {
        if (alias.length < 3) continue;
        if (plain == alias || plain.startsWith('$alias ')) return brand;
      }
      return null;
    });
  }

  /// Brands offered for planned payments that [query] starts to name, the
  /// best first: those for [type] before the rest, a name starting with it
  /// before a word in it starting with it, then shorter names first.
  static List<Brand> search(String query, {PlannedType? type, int limit = 6}) {
    final plain = plainName(query);
    if (plain.isEmpty) return const [];
    final scored = <(int, Brand)>[];
    for (final brand in brands) {
      if (brand.types.isEmpty) continue;
      int? best;
      for (final name in brand.names) {
        final score = name.startsWith(plain)
            ? 0
            : name.contains(' $plain')
            ? 1
            : null;
        if (score != null && (best == null || score < best)) best = score;
      }
      if (best == null) continue;
      final isOther = type != null && !brand.types.contains(type);
      scored.add(((isOther ? 10 : 0) + best, brand));
    }
    scored.sort((x, y) {
      final byScore = x.$1.compareTo(y.$1);
      return byScore != 0
          ? byScore
          : x.$2.name.length.compareTo(y.$2.name.length);
    });
    return [for (final (_, brand) in scored.take(limit)) brand];
  }
}
