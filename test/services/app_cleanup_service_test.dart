import 'package:flutter_test/flutter_test.dart';
import 'package:clock_analog/services/app_cleanup_service.dart';

void main() {
  test('deletes a snapshot sequentially and counts partial failures', () async {
    final calls = <String>[];
    final service = AppCleanupService();

    final result = await service.deleteNoteIds(<String>['past', 'active'], (
      id,
    ) async {
      calls.add(id);
      return id == 'past';
    });

    expect(calls, <String>['past', 'active']);
    expect(result.deletedCount, 1);
    expect(result.failedCount, 1);
    expect(result.errors.single, contains('active'));
  });
}
