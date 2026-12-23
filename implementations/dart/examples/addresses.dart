import '../lib/hegel.dart';

void main() {
  check(
    (tc) {
      final id = tc.uuid(version: 4);
      print(id);
      return id[12] == '4' && '89ab'.contains(id[16]);
    },
    seed: 1,
    cases: 11,
  );
}
