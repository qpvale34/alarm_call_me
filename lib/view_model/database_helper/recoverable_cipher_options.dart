// SQLCipher checks its concrete type before attaching the key. sqflite_common
// also casts options to its own type when reusing a native transaction.
// Keep both packages pinned until SQLCipher supports that recovery API.
// ignore: implementation_imports
import 'package:sqflite_common/src/open_options.dart';
// ignore: implementation_imports
import 'package:sqflite_sqlcipher/src/sql_cipher_open_options.dart';

class RecoverableCipherOptions extends SqfliteSqlCipherOpenDatabaseOptions
    implements SqfliteOpenDatabaseOptions {
  RecoverableCipherOptions({
    required String password,
    super.version,
    super.onCreate,
    super.onUpgrade,
  }) : super(password: password);

  @override
  final bool rollbackActiveTransactionOnOpen = true;
}
