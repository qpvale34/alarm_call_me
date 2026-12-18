import 'package:clock_analog/view_model/database_helper/recoverable_cipher_options.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_sqlcipher/sqflite.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a restarted engine reuses the encrypted DB and rolls back stale work',
      () async {
    const channel = MethodChannel('com.davidmartos96.sqflite_sqlcipher');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      if (call.method == 'openDatabase') {
        return {'id': 42, 'recovered': true, 'recoveredInTransaction': true};
      }
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final options = RecoverableCipherOptions(password: 'test-key');
    final database = await databaseFactory.openDatabase('/test/recovered.db',
        options: options);
    addTearDown(database.close);
    final open = calls.singleWhere((call) => call.method == 'openDatabase');
    expect(open.arguments['password'], 'test-key');
    expect(options.toString(), isNot(contains('test-key')));
    expect(
        calls.where((call) =>
            call.method == 'execute' &&
            call.arguments['sql'] == 'ROLLBACK' &&
            call.arguments['id'] == 42),
        hasLength(1));
    expect(database.isOpen, isTrue);
  });
}
