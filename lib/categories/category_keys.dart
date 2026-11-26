/// Stored identifiers, independent of labels and Flutter icon code points.
const categoryIconKeys = {
  'category',
  'food',
  'groceries',
  'housing',
  'transport',
  'utilities',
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
};

const airtimeCategoryId = 'category:airtime';
const utilitiesCategoryId = 'category:utilities';

String uncategorizedCategoryId(bool income) =>
    income ? 'category:uncategorized_income' : 'category:uncategorized_expense';

String defaultCategoryIconKey(String? id) => switch (id) {
  'category:gift_received' => 'gift',
  'category:food' => 'groceries',
  'category:restaurants' => 'food',
  'category:housing' ||
  'category:transport' ||
  'category:utilities' ||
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
  'category:software' => id!.substring('category:'.length),
  'category:loan_repayment' ||
  'category:loan_received' ||
  'category:loan_lent' ||
  'category:loan_collected' => 'loan',
  _ => 'category',
};
