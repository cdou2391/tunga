/// Stored identifiers, independent of labels and Flutter icon code points.
const categoryIconKeys = {
  'category',
  'food',
  'groceries',
  'housing',
  'transport',
  'utilities',
  'electricity',
  'water',
  'airtime',
  'health',
  'education',
  'family',
  'shopping',
  'entertainment',
  'salary',
  'business',
  'gift',
  'fees',
  'travel',
  'fitness',
  'pets',
  'savings',
  'subscriptions',
  'bills',
  'software',
  'loan',
  'taxes',
};

const airtimeCategoryId = 'category:airtime';
const utilitiesCategoryId = 'category:utilities';
const electricityCategoryId = 'category:electricity';
const waterCategoryId = 'category:water';
const taxesCategoryId = 'category:taxes';

/// Whether a category is the one taxes go in: the built-in one, or the
/// person's own by that name, which it isn't added beside.
bool isTaxesCategory(String id, String name) =>
    id == taxesCategoryId || name.trim().toLowerCase() == 'taxes';

final RegExp _electricity = RegExp(
  r'\b(?:EUCL|REG|Cash ?Power|electricity)\b',
  caseSensitive: false,
);
final RegExp _water = RegExp(r'\b(?:WASAC|water)\b', caseSensitive: false);

/// The category for a utility bill, from what it says it paid: Electricity,
/// Water, or else Other utilities.
String utilityCategoryId(String text) => _electricity.hasMatch(text)
    ? electricityCategoryId
    : _water.hasMatch(text)
    ? waterCategoryId
    : utilitiesCategoryId;

String uncategorizedCategoryId(bool income) =>
    income ? 'category:uncategorized_income' : 'category:uncategorized_expense';

String defaultCategoryIconKey(String? id) => switch (id) {
  'category:gift_received' => 'gift',
  'category:food' => 'groceries',
  'category:restaurants' => 'food',
  'category:housing' ||
  'category:transport' ||
  'category:utilities' ||
  'category:electricity' ||
  'category:water' ||
  'category:airtime' ||
  'category:health' ||
  'category:education' ||
  'category:family' ||
  'category:shopping' ||
  'category:entertainment' ||
  'category:salary' ||
  'category:business' ||
  'category:fees' ||
  'category:subscriptions' ||
  'category:bills' ||
  'category:taxes' ||
  'category:software' => id!.substring('category:'.length),
  'category:loan_repayment' ||
  'category:loan_received' ||
  'category:loan_lent' ||
  'category:loan_collected' => 'loan',
  _ => 'category',
};
