/// Planned payments become bills or subscriptions, may name a brand, may
/// have an estimated amount, and may repeat every few weeks, months or years.
/// Nothing is rebuilt or removed: columns are only added.
///
/// Existing payments become bills. Only a repeating one whose whole name is,
/// or starts with, a subscription tunga knew in this version becomes a
/// subscription, with its brand; one naming a utility stays a bill and gets
/// its brand. Income and loan installments are neither. The names are written
/// out here, so later changes to the brands never change this step.
const List<String> schemaV37 = [
  '''
ALTER TABLE planned_payments ADD COLUMN payment_type TEXT
  CHECK (payment_type IS NULL OR payment_type IN ('BILL', 'SUBSCRIPTION'))
''',
  'ALTER TABLE planned_payments ADD COLUMN brand_id TEXT',
  '''
ALTER TABLE planned_payments ADD COLUMN amount_is_estimate INTEGER NOT NULL
  DEFAULT 0 CHECK (amount_is_estimate IN (0, 1))
''',
  '''
ALTER TABLE planned_schedules ADD COLUMN every INTEGER NOT NULL DEFAULT 1
  CHECK (every >= 1)
''',
  '''
UPDATE planned_payments SET brand_id = CASE
    WHEN lower(trim(title)) = 'playstation plus' OR lower(trim(title)) LIKE 'playstation plus %'
      THEN 'brand:playstation_plus'
    WHEN lower(trim(title)) = 'youtube premium' OR lower(trim(title)) LIKE 'youtube premium %'
      THEN 'brand:youtube_premium'
    WHEN lower(trim(title)) = 'creative cloud' OR lower(trim(title)) LIKE 'creative cloud %'
      THEN 'brand:adobe'
    WHEN lower(trim(title)) = 'google storage' OR lower(trim(title)) LIKE 'google storage %'
      THEN 'brand:google_one'
    WHEN lower(trim(title)) = 'apple tv plus' OR lower(trim(title)) LIKE 'apple tv plus %'
      THEN 'brand:apple_tv_plus'
    WHEN lower(trim(title)) = 'microsoft 365' OR lower(trim(title)) LIKE 'microsoft 365 %'
      THEN 'brand:microsoft_365'
    WHEN lower(trim(title)) = 'youtube music' OR lower(trim(title)) LIKE 'youtube music %'
      THEN 'brand:youtube_music'
    WHEN lower(trim(title)) = 'amazon prime' OR lower(trim(title)) LIKE 'amazon prime %'
      THEN 'brand:prime_video'
    WHEN lower(trim(title)) = 'apple music' OR lower(trim(title)) LIKE 'apple music %'
      THEN 'brand:apple_music'
    WHEN lower(trim(title)) = 'disney plus' OR lower(trim(title)) LIKE 'disney plus %'
      THEN 'brand:disney_plus'
    WHEN lower(trim(title)) = 'playstation' OR lower(trim(title)) LIKE 'playstation %'
      THEN 'brand:playstation_plus'
    WHEN lower(trim(title)) = 'prime video' OR lower(trim(title)) LIKE 'prime video %'
      THEN 'brand:prime_video'
    WHEN lower(trim(title)) = 'canal plus' OR lower(trim(title)) LIKE 'canal plus %'
      THEN 'brand:canal_plus'
    WHEN lower(trim(title)) = 'cash power' OR lower(trim(title)) LIKE 'cash power %'
      THEN 'brand:reg'
    WHEN lower(trim(title)) = 'google one' OR lower(trim(title)) LIKE 'google one %'
      THEN 'brand:google_one'
    WHEN lower(trim(title)) = 'office 365' OR lower(trim(title)) LIKE 'office 365 %'
      THEN 'brand:microsoft_365'
    WHEN lower(trim(title)) = 'perplexity' OR lower(trim(title)) LIKE 'perplexity %'
      THEN 'brand:perplexity'
    WHEN lower(trim(title)) = 'anthropic' OR lower(trim(title)) LIKE 'anthropic %'
      THEN 'brand:claude'
    WHEN lower(trim(title)) = 'apple one' OR lower(trim(title)) LIKE 'apple one %'
      THEN 'brand:apple_one'
    WHEN lower(trim(title)) = 'apple tv+' OR lower(trim(title)) LIKE 'apple tv+ %'
      THEN 'brand:apple_tv_plus'
    WHEN lower(trim(title)) = 'audiomack' OR lower(trim(title)) LIKE 'audiomack %'
      THEN 'brand:audiomack'
    WHEN lower(trim(title)) = 'cashpower' OR lower(trim(title)) LIKE 'cashpower %'
      THEN 'brand:reg'
    WHEN lower(trim(title)) = 'game pass' OR lower(trim(title)) LIKE 'game pass %'
      THEN 'brand:xbox'
    WHEN lower(trim(title)) = 'google ai' OR lower(trim(title)) LIKE 'google ai %'
      THEN 'brand:gemini'
    WHEN lower(trim(title)) = 'microsoft' OR lower(trim(title)) LIKE 'microsoft %'
      THEN 'brand:microsoft_365'
    WHEN lower(trim(title)) = 'photoshop' OR lower(trim(title)) LIKE 'photoshop %'
      THEN 'brand:adobe'
    WHEN lower(trim(title)) = 'apple tv' OR lower(trim(title)) LIKE 'apple tv %'
      THEN 'brand:apple_tv_plus'
    WHEN lower(trim(title)) = 'chat gpt' OR lower(trim(title)) LIKE 'chat gpt %'
      THEN 'brand:chatgpt'
    WHEN lower(trim(title)) = 'duolingo' OR lower(trim(title)) LIKE 'duolingo %'
      THEN 'brand:duolingo'
    WHEN lower(trim(title)) = 'linkedin' OR lower(trim(title)) LIKE 'linkedin %'
      THEN 'brand:linkedin'
    WHEN lower(trim(title)) = 'starlink' OR lower(trim(title)) LIKE 'starlink %'
      THEN 'brand:starlink'
    WHEN lower(trim(title)) = 'audible' OR lower(trim(title)) LIKE 'audible %'
      THEN 'brand:audible'
    WHEN lower(trim(title)) = 'chatgpt' OR lower(trim(title)) LIKE 'chatgpt %'
      THEN 'brand:chatgpt'
    WHEN lower(trim(title)) = 'copilot' OR lower(trim(title)) LIKE 'copilot %'
      THEN 'brand:github'
    WHEN lower(trim(title)) = 'disney+' OR lower(trim(title)) LIKE 'disney+ %'
      THEN 'brand:disney_plus'
    WHEN lower(trim(title)) = 'dropbox' OR lower(trim(title)) LIKE 'dropbox %'
      THEN 'brand:dropbox'
    WHEN lower(trim(title)) = 'hbo max' OR lower(trim(title)) LIKE 'hbo max %'
      THEN 'brand:hbo_max'
    WHEN lower(trim(title)) = 'netflix' OR lower(trim(title)) LIKE 'netflix %'
      THEN 'brand:netflix'
    WHEN lower(trim(title)) = 'ps plus' OR lower(trim(title)) LIKE 'ps plus %'
      THEN 'brand:playstation_plus'
    WHEN lower(trim(title)) = 'showmax' OR lower(trim(title)) LIKE 'showmax %'
      THEN 'brand:showmax'
    WHEN lower(trim(title)) = 'spotify' OR lower(trim(title)) LIKE 'spotify %'
      THEN 'brand:spotify'
    WHEN lower(trim(title)) = 'youtube' OR lower(trim(title)) LIKE 'youtube %'
      THEN 'brand:youtube_premium'
    WHEN lower(trim(title)) = 'canal+' OR lower(trim(title)) LIKE 'canal+ %'
      THEN 'brand:canal_plus'
    WHEN lower(trim(title)) = 'claude' OR lower(trim(title)) LIKE 'claude %'
      THEN 'brand:claude'
    WHEN lower(trim(title)) = 'deezer' OR lower(trim(title)) LIKE 'deezer %'
      THEN 'brand:deezer'
    WHEN lower(trim(title)) = 'disney' OR lower(trim(title)) LIKE 'disney %'
      THEN 'brand:disney_plus'
    WHEN lower(trim(title)) = 'gemini' OR lower(trim(title)) LIKE 'gemini %'
      THEN 'brand:gemini'
    WHEN lower(trim(title)) = 'github' OR lower(trim(title)) LIKE 'github %'
      THEN 'brand:github'
    WHEN lower(trim(title)) = 'icloud' OR lower(trim(title)) LIKE 'icloud %'
      THEN 'brand:icloud'
    WHEN lower(trim(title)) = 'notion' OR lower(trim(title)) LIKE 'notion %'
      THEN 'brand:notion'
    WHEN lower(trim(title)) = 'openai' OR lower(trim(title)) LIKE 'openai %'
      THEN 'brand:chatgpt'
    WHEN lower(trim(title)) = 'adobe' OR lower(trim(title)) LIKE 'adobe %'
      THEN 'brand:adobe'
    WHEN lower(trim(title)) = 'canal' OR lower(trim(title)) LIKE 'canal %'
      THEN 'brand:canal_plus'
    WHEN lower(trim(title)) = 'canva' OR lower(trim(title)) LIKE 'canva %'
      THEN 'brand:canva'
    WHEN lower(trim(title)) = 'figma' OR lower(trim(title)) LIKE 'figma %'
      THEN 'brand:figma'
    WHEN lower(trim(title)) = 'prime' OR lower(trim(title)) LIKE 'prime %'
      THEN 'brand:prime_video'
    WHEN lower(trim(title)) = 'wasac' OR lower(trim(title)) LIKE 'wasac %'
      THEN 'brand:wasac'
    WHEN lower(trim(title)) = 'dstv' OR lower(trim(title)) LIKE 'dstv %'
      THEN 'brand:dstv'
    WHEN lower(trim(title)) = 'eucl' OR lower(trim(title)) LIKE 'eucl %'
      THEN 'brand:reg'
    WHEN lower(trim(title)) = 'xbox' OR lower(trim(title)) LIKE 'xbox %'
      THEN 'brand:xbox'
    WHEN lower(trim(title)) = 'zoom' OR lower(trim(title)) LIKE 'zoom %'
      THEN 'brand:zoom'
    WHEN lower(trim(title)) = 'hbo' OR lower(trim(title)) LIKE 'hbo %'
      THEN 'brand:hbo_max'
    WHEN lower(trim(title)) = 'reg' OR lower(trim(title)) LIKE 'reg %'
      THEN 'brand:reg'
  END
WHERE direction = 'OUT' AND kind <> 'LOAN_INSTALLMENT'
''',
  '''
UPDATE planned_payments SET payment_type = CASE
    WHEN kind = 'RECURRING' AND brand_id IN (
      'brand:adobe',
      'brand:apple_music',
      'brand:apple_one',
      'brand:apple_tv_plus',
      'brand:audible',
      'brand:audiomack',
      'brand:canva',
      'brand:chatgpt',
      'brand:claude',
      'brand:deezer',
      'brand:disney_plus',
      'brand:dropbox',
      'brand:duolingo',
      'brand:figma',
      'brand:gemini',
      'brand:github',
      'brand:google_one',
      'brand:hbo_max',
      'brand:icloud',
      'brand:linkedin',
      'brand:microsoft_365',
      'brand:netflix',
      'brand:notion',
      'brand:perplexity',
      'brand:playstation_plus',
      'brand:prime_video',
      'brand:showmax',
      'brand:spotify',
      'brand:xbox',
      'brand:youtube_music',
      'brand:youtube_premium',
      'brand:zoom'
    )
    THEN 'SUBSCRIPTION'
    ELSE 'BILL'
  END
WHERE direction = 'OUT' AND kind <> 'LOAN_INSTALLMENT'
''',
];
