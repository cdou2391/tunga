import 'dart:math';

/// Leaves out 0, O, 1, and I, so a reference is easy to read out.
const String _alphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';

final Random _random = Random.secure();

/// A short reference a person can read, such as `RNG-7K3F9Q2M`. It's random, so
/// it doesn't reveal how many transactions someone has.
String newReference() {
  final code = List.generate(
    8,
    (_) => _alphabet[_random.nextInt(_alphabet.length)],
  ).join();
  return 'RNG-$code';
}
