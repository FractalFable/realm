import 'package:meta/meta.dart';

/// Deterministic 32-bit PRNG (xorshift32) safe across Dart VM and Web JS.
///
/// Always returns a new [SeededRng] alongside each sample so game state
/// remains strictly immutable and replays reproduce bit-for-bit.
@immutable
final class SeededRng {
  /// Creates a generator initialized from [seed].
  factory SeededRng(int seed) {
    final normalized = seed & _mask32;
    return SeededRng.fromState(normalized == 0 ? _defaultNonZero : normalized);
  }

  /// Restores a generator from its exact internal 32-bit [state].
  const SeededRng.fromState(this.state)
    : assert(state != 0, 'SeededRng state must be non-zero.');

  static const _mask32 = 0xFFFFFFFF;
  static const _defaultNonZero = 0x6D2B79F5;

  /// Current non-zero 32-bit internal state.
  final int state;

  /// Produces the next unsigned 32-bit integer and updated generator.
  (int, SeededRng) nextUint32() {
    var x = state & _mask32;
    x ^= (x << 13) & _mask32;
    x ^= (x >>> 17) & _mask32;
    x ^= (x << 5) & _mask32;
    final nextState = x == 0 ? _defaultNonZero : x;
    return (nextState, SeededRng.fromState(nextState));
  }

  /// Produces an integer in `[0, max)` and the updated generator.
  (int, SeededRng) nextInt(int max) {
    if (max <= 0) {
      throw RangeError.value(max, 'max', 'Must be positive.');
    }
    final (value, next) = nextUint32();
    return (value % max, next);
  }

  /// Returns a deterministically Fisher-Yates shuffled copy of [items].
  (List<T>, SeededRng) shuffle<T>(List<T> items) {
    final copy = List<T>.of(items);
    var rng = this;
    for (var i = copy.length - 1; i > 0; i--) {
      final (j, next) = rng.nextInt(i + 1);
      rng = next;
      final tmp = copy[i];
      copy[i] = copy[j];
      copy[j] = tmp;
    }
    return (copy, rng);
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) || (other is SeededRng && other.state == state);

  @override
  int get hashCode => state.hashCode;
}
