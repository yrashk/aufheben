import '../lib/hegel.dart';

int next(int index, int length) => (index + 1) % length;

void main() {
  final failure = check((tc) {
    // A positive length makes the last position a legal starting point.
    final length = tc.integer(1, 20);
    return next(length - 1, length) == 0;
  }, seed: 42, cases: 100);
  print(failure?.choices ?? 'Passed');
}
