import 'package:flutter_test/flutter_test.dart';
import 'package:mindpal/core/key_value_store.dart';

void main() {
  test('the memory store reads, writes, overwrites and deletes', () async {
    final s = MemoryKeyValueStore();
    expect(await s.read('a'), isNull);
    await s.write('a', '1');
    expect(await s.read('a'), '1');
    await s.write('a', '2');
    expect(await s.read('a'), '2');
    await s.delete('a');
    expect(await s.read('a'), isNull);
  });

  test('deleting a missing key does nothing', () async {
    final s = MemoryKeyValueStore();
    await s.delete('missing');
    expect(s.data, isEmpty);
  });

  test('keys do not leak into each other', () async {
    final s = MemoryKeyValueStore();
    await s.write('a', '1');
    await s.write('b', '2');
    await s.delete('a');
    expect(await s.read('b'), '2');
  });
}
