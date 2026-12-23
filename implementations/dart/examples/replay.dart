import '../lib/hegel.dart';

void main() {
  final halfway = 1 + 1 / 16777216;
  final (value, tc) = replayFloat(halfway, width: 32);
  print(value);
  print(tc.choices.single['value']);
}
