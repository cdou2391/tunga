/// What shows in place of an amount while balances are hidden.
const String hiddenAmount = '••••••';

/// What a screen reader says for [text]: a hidden amount is read as "hidden"
/// rather than as a row of dots.
String spokenAmount(String text) => text.replaceAll(hiddenAmount, 'hidden');
