/// Category presentation is saved independently of the category's name.
const List<String> schemaV9 = [
  "ALTER TABLE categories ADD COLUMN icon_key TEXT NOT NULL DEFAULT 'category'",
  '''
UPDATE categories SET icon_key = CASE id
  WHEN 'category:gift_received' THEN 'gift'
  ELSE substr(id, 10)
END
WHERE id IN ('category:food', 'category:housing', 'category:transport',
  'category:utilities', 'category:airtime', 'category:health',
  'category:education', 'category:family', 'category:shopping',
  'category:entertainment', 'category:salary', 'category:business',
  'category:gift_received', 'category:fees')
''',
];
