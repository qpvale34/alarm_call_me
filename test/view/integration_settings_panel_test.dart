import 'package:clock_analog/services/backup_share_service.dart';
import 'package:clock_analog/services/portable_backup_service.dart';
import 'package:clock_analog/services/premium_service.dart';
import 'package:clock_analog/view/settings_view/integration_settings_panel.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter_neumorphic_plus/flutter_neumorphic.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _NoOpBackupShareService extends BackupShareService {
  @override
  Future<void> cleanupExpiredExports() async {}
}

class _BackupPicker extends FilePickerPlatform {
  final calls = <(FileType, List<String>?)>[];
  PlatformFile? pickedFile;

  @override
  Future<PlatformFile?> pickFile({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    int compressionQuality = 0,
    AndroidOptions androidOptions = const AndroidOptions(),
    DarwinOptions darwinOptions = const DarwinOptions(),
    WindowsOptions windowsOptions = const WindowsOptions(),
    LinuxOptions linuxOptions = const LinuxOptions(),
    WebOptions webOptions = const WebOptions(),
  }) async {
    calls.add((type, allowedExtensions));
    return pickedFile;
  }
}

final class _UnrelatedFile extends PlatformFile {
  @override
  String get name => 'unrelated.txt';

  @override
  Never noSuchMethod(Invocation invocation) =>
      throw StateError('Unexpected file access: ${invocation.memberName}');
}

Future<void> _pumpPanel(
  WidgetTester tester, {
  required bool unlocked,
  KeepFilePicker? keepFilePicker,
}) async {
  SharedPreferences.setMockInitialValues({'premium_unlocked': unlocked});
  final premium = PremiumService(
    purchaseProductId: '',
    publishEntitlement: (_) async {},
  );
  addTearDown(premium.dispose);
  await tester.pumpWidget(
    NeumorphicTheme(
      child: MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: IntegrationSettingsPanel(
              premiumService: premium,
              shareService: _NoOpBackupShareService(),
              keepFilePicker: keepFilePicker,
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _tapAction(WidgetTester tester, String key) async {
  final action = find.byKey(Key(key));
  await tester.ensureVisible(action);
  await tester.tap(action);
  await tester.pumpAndSettle();
}

void main() {
  late _BackupPicker picker;

  setUp(() {
    final original = FilePickerPlatform.instance;
    picker = _BackupPicker();
    FilePickerPlatform.instance = picker;
    addTearDown(() => FilePickerPlatform.instance = original);
  });

  testWidgets('unencrypted backup appears between encrypted backup and restore',
      (tester) async {
    await _pumpPanel(tester, unlocked: true);
    final encrypted = find.byKey(const Key('backup_encrypted_export_btn'));
    final plain = find.byKey(const Key('backup_plain_export_btn'));
    final restore = find.byKey(const Key('backup_restore_btn'));
    expect(find.text('Şifresiz yedek oluştur'), findsOneWidget);
    expect(
        tester.getCenter(encrypted).dy, lessThan(tester.getCenter(plain).dy));
    expect(tester.getCenter(plain).dy, lessThan(tester.getCenter(restore).dy));
  });

  testWidgets('locked backup actions open Premium before starting',
      (tester) async {
    var keepPicks = 0;
    await _pumpPanel(
      tester,
      unlocked: false,
      keepFilePicker: () async {
        keepPicks++;
        return null;
      },
    );

    for (final key in [
      'backup_encrypted_export_btn',
      'backup_plain_export_btn',
      'backup_restore_btn',
      'keep_import_guide_btn',
    ]) {
      await _tapAction(tester, key);
      final rewardDialog = find.byKey(const Key('premium-reward-dialog'));
      expect(rewardDialog, findsOneWidget);
      await tester.tap(find.byKey(const Key('premium-reward-decline')));
      await tester.pumpAndSettle();
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.byType(BottomSheet), findsNothing);
    }

    expect(picker.calls, isEmpty);
    expect(keepPicks, 0);
  });

  testWidgets('Premium opens export dialogs and the Keep picker',
      (tester) async {
    var keepPicks = 0;
    await _pumpPanel(
      tester,
      unlocked: true,
      keepFilePicker: () async {
        keepPicks++;
        return null;
      },
    );

    await _tapAction(tester, 'backup_encrypted_export_btn');
    expect(find.byType(TextField), findsNWidgets(2));
    Navigator.of(tester.element(find.byType(AlertDialog))).pop();
    await tester.pumpAndSettle();

    await _tapAction(tester, 'backup_plain_export_btn');
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
    Navigator.of(tester.element(find.byType(AlertDialog))).pop();
    await tester.pumpAndSettle();

    await _tapAction(tester, 'keep_import_guide_btn');
    await _tapAction(tester, 'keep_sheet_pick_file_btn');
    expect(keepPicks, 1);
    expect(find.byKey(const Key('premium-reward-dialog')), findsNothing);
  });

  testWidgets('Android restore accepts unknown MIME and validates extension',
      (tester) async {
    picker.pickedFile = _UnrelatedFile();
    await _pumpPanel(tester, unlocked: true);

    await _tapAction(tester, 'backup_restore_btn');

    expect(picker.calls, [(FileType.any, null)]);
    expect(find.text('Yedek içeriği geçersiz veya bozulmuş.'), findsOneWidget);
    expect(find.byType(AlertDialog), findsNothing);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('desktop restore filters the two supported extensions',
      (tester) async {
    await _pumpPanel(tester, unlocked: true);

    await _tapAction(tester, 'backup_restore_btn');

    final (type, extensions) = picker.calls.single;
    expect(type, FileType.custom);
    expect(extensions, [
      PortableBackupService.extension,
      PortableBackupService.plainJsonExtension,
    ]);
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));
}
