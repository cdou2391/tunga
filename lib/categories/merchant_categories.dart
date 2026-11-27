/// Categories from the merchant's name: a payment to a shop whose name says
/// what it sells, such as `SIMBA SUPERMARKET` or `Kigali Mini Market`, takes
/// that category when nothing better says otherwise.
///
/// Whole words only, so `MARKETING` isn't a market. Each rule names a
/// built-in category, and it's used only while the person still has it.
final List<(String, RegExp)> _rules = [
  (
    'category:food',
    // Market, supermarket, mini market, mini-market, minimarket, hypermarket,
    // mart, marché, supermarché, alimentation, grocery, épicerie.
    _words(
      r'(?:super|mini|hyper)?[\s-]?(?:markets?|marts?|march[eé]s?)'
      r'|alimentations?|grocery|groceries|grocer|[eé]piceries?',
    ),
  ),
  (
    'category:health',
    _words(r'pharmac(?:y|ies|ie)|clinics?|cliniques?|hospitals?|hopital'),
  ),
  (
    'category:restaurants',
    _words(r'restaurants?|resto|caf[eé]s?|coffee|bistro|pizzerias?'),
  ),
];

/// The built-in category [merchant]'s name points to, if any.
String? categoryForMerchant(String? merchant) {
  if (merchant == null || merchant.trim().isEmpty) return null;
  for (final (category, words) in _rules) {
    if (words.hasMatch(merchant)) return category;
  }
  return null;
}

/// [pattern] as whole words, in any case.
RegExp _words(String pattern) => RegExp(
  r'(?<![\p{L}\p{N}])(?:' + pattern + r')(?![\p{L}\p{N}])',
  caseSensitive: false,
  unicode: true,
);
