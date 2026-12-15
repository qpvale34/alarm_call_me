import 'package:clock_analog/view/common_widget/premium_badge.dart';
import 'dart:io';
import 'dart:typed_data';

import 'package:clock_analog/services/backup_limits.dart';
import 'package:clock_analog/services/backup_share_service.dart';
import 'package:clock_analog/services/keep_import_service.dart';
import 'package:clock_analog/services/portable_backup_service.dart';
import 'package:clock_analog/services/premium_service.dart';
import 'package:clock_analog/utils/localization_utils.dart';
import 'package:clock_analog/view/common_widget/premium_feature_gate.dart';
import 'package:clock_analog/view_model/bloc/note_bloc/note_cubit.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_neumorphic_plus/flutter_neumorphic.dart';
import 'package:intl/intl.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

typedef KeepTakeoutLauncher = Future<bool> Function(Uri uri);
typedef KeepFilePicker = Future<List<KeepImportInputFile>?> Function();

class IntegrationSettingsPanel extends StatefulWidget {
  final PortableBackupService? backupService;
  final BackupShareService? shareService;
  final KeepImportService? keepImportService;
  final KeepTakeoutLauncher? takeoutLauncher;
  final KeepFilePicker? keepFilePicker;
  final PremiumService? premiumService;

  const IntegrationSettingsPanel({
    super.key,
    this.backupService,
    this.shareService,
    this.keepImportService,
    this.takeoutLauncher,
    this.keepFilePicker,
    this.premiumService,
  });

  @override
  State<IntegrationSettingsPanel> createState() =>
      _IntegrationSettingsPanelState();
}

class _IntegrationSettingsPanelState extends State<IntegrationSettingsPanel> {
  late final PortableBackupService _backup =
      widget.backupService ?? PortableBackupService();
  late final BackupShareService _share =
      widget.shareService ?? BackupShareService();
  late final KeepImportService _keepImport =
      widget.keepImportService ?? KeepImportService();

  bool _busy = false;
  bool _includeArchivedKeep = true;

  @override
  void initState() {
    super.initState();
    _share.cleanupExpiredExports();
  }

  Future<void> _runPremium(Future<void> Function() operation) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final allowed = await ensurePremiumAccess(Navigator.of(context),
          service: widget.premiumService);
      if (!allowed || !mounted) return;
      await operation();
    } on BackupTooLargeException {
      _notify(
          trOrFallback(
              'backup.too_large', 'Yedek güvenli boyut sınırını aşıyor.'),
          error: true);
    } catch (error) {
      _notify('İşlem başarısız: $error', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _notify(String text, {bool error = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(text),
        backgroundColor: error ? Colors.red.shade700 : null,
      ),
    );
  }

  Future<String?> _getPassword({required bool confirm}) {
    var password = '';
    var confirmation = '';
    return showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(confirm
            ? trOrFallback('backup.passwordCreate', 'Yedek parolası oluştur')
            : trOrFallback('backup.passwordPrompt', 'Yedek parolası')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              onChanged: (value) => password = value,
              obscureText: true,
              decoration: InputDecoration(
                labelText: trOrFallback('backup.password', 'Parola'),
                helperText: trOrFallback('backup.passwordHelp',
                    'En az 8 karakter. Parola saklanmaz.'),
              ),
            ),
            if (confirm)
              TextField(
                onChanged: (value) => confirmation = value,
                obscureText: true,
                decoration: InputDecoration(
                    labelText: trOrFallback(
                        'backup.passwordConfirm', 'Parolayı doğrula')),
              ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text(trOrFallback('picker.cancel', 'İptal')),
          ),
          FilledButton(
            onPressed: () {
              if (password.length < 8) return;
              if (confirm && password != confirmation) return;
              Navigator.pop(dialogContext, password);
            },
            child: Text(trOrFallback('picker.ok', 'Tamam')),
          ),
        ],
      ),
    );
  }

  String _timestamp() => DateFormat('yyyy-MM-dd_HH-mm').format(DateTime.now());

  Future<void> _shareEncryptedBackup() => _runPremium(() async {
        final password = await _getPassword(confirm: true);
        if (password == null) return;
        final bytes = await _backup.createEncryptedBackup(password);
        final result = await _share.shareBytes(
          bytes: bytes,
          fileName:
              'not_asistani_yedek_${_timestamp()}.${PortableBackupService.extension}',
          mimeType: 'application/octet-stream',
          title: trOrFallback(
              'backup.encryptedShareTitle', 'Not Asistanı şifreli yedeği'),
        );
        if (result.status != ShareResultStatus.dismissed) {
          _notify(trOrFallback('backup.encryptedShareDone',
              'Paylaşım hedefinden şifreli yedeğinizi kaydedin.'));
        }
      });

  Future<void> _sharePlainJson() => _runPremium(() async {
        final approved = await showDialog<bool>(
              context: context,
              builder: (dialogContext) => AlertDialog(
                title: Text(trOrFallback(
                    'backup.plainShareTitle', 'Şifresiz JSON dışa aktarımı')),
                content: Text(trOrFallback('backup.plainShareWarning',
                    'Bu dosya şifrelenmez. Dosyayı alan herkes not başlıklarını, metinlerini ve alarm bilgilerini okuyabilir. Medya dosyaları eklenmez. Gizli veriler için şifreli yedek kullanın.')),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(dialogContext, false),
                    child: Text(trOrFallback('picker.cancel', 'İptal')),
                  ),
                  FilledButton(
                    onPressed: () => Navigator.pop(dialogContext, true),
                    child: Text(trOrFallback(
                        'backup.plainShareAccept', 'Riski anlıyorum, paylaş')),
                  ),
                ],
              ),
            ) ??
            false;
        if (!approved) return;
        final bytes = await _backup.createPlainJsonExport();
        final result = await _share.shareBytes(
          bytes: bytes,
          fileName: 'not_asistani_notlar_${_timestamp()}.json',
          mimeType: 'application/json',
          title: trOrFallback(
              'backup.plainShareTitle', 'Şifresiz JSON dışa aktarımı'),
        );
        if (result.status != ShareResultStatus.dismissed) {
          _notify(trOrFallback('backup.plainShareDone',
              'Şifresiz JSON paylaşım menüsüne gönderildi.'));
        }
      });

  Future<void> _restoreBackup() => _runPremium(() async {
        // Android document providers can assign any MIME type to this extension.
        final isAndroid = defaultTargetPlatform == TargetPlatform.android;
        final file = await FilePicker.pickFile(
          type: isAndroid ? FileType.any : FileType.custom,
          allowedExtensions: isAndroid
              ? null
              : const [
                  PortableBackupService.extension,
                  PortableBackupService.plainJsonExtension,
                ],
        );
        if (file == null || !mounted) return;
        try {
          final extension = file.extension?.toLowerCase();
          final plain = extension == PortableBackupService.plainJsonExtension;
          if (!plain && extension != PortableBackupService.extension) {
            throw const FormatException();
          }
          final maxBytes = plain
              ? BackupLimits.maxPlainJsonBytes
              : BackupLimits.maxEnvelopeBytes;
          final path = file.path ?? file.xFile.path;
          if (path.isEmpty) throw const FormatException();
          final backupFile = File(path);
          if (await backupFile.length() > maxBytes) {
            throw const BackupTooLargeException();
          }

          if (!mounted) return;
          final String? password;
          if (plain) {
            if (!await _confirmPlainJsonRestore()) return;
            password = null;
          } else {
            password = await _getPassword(confirm: false);
            if (password == null) return;
          }
          final handle = await backupFile.open();
          final Uint8List bytes;
          try {
            final size = await handle.length();
            if (size > maxBytes) throw const BackupTooLargeException();
            bytes = await handle.read(size + 1);
            if (bytes.length > maxBytes) throw const BackupTooLargeException();
          } finally {
            await handle.close();
          }
          final restored = password == null
              ? await _backup.restorePlainJson(bytes)
              : await _backup.restoreEncryptedBackup(bytes, password);
          if (mounted) {
            try {
              await context.read<NoteCubit>().loadNotes(showLoading: false);
            } catch (_) {}
          }
          _notify(
            trOrFallback('backup.restoreDone',
                        '{added} not eklendi, {updated} güncellendi, {skipped} atlandı.')
                    .replaceAll('{added}', '${restored.added}')
                    .replaceAll('{updated}', '${restored.updated}')
                    .replaceAll('{skipped}', '${restored.skipped}') +
                _conflictNotice(restored.notificationFallbacks),
          );
        } on FormatException {
          _notify(
              trOrFallback(
                  'backup.invalid', 'Yedek içeriği geçersiz veya bozulmuş.'),
              error: true);
        }
      });

  Future<bool> _confirmPlainJsonRestore() async =>
      await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text(trOrFallback(
              'backup.plainRestoreTitle', 'Şifresiz JSON geri yükle')),
          content: Text(trOrFallback('backup.plainRestoreBody',
              'Bu dışa aktarım medya dosyalarını içermez. Yalnız metin ve alarm bilgileri içe aktarılacaktır.')),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: Text(trOrFallback('picker.cancel', 'İptal')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: Text(trOrFallback('backup.restore', 'Yedek Yükle')),
            ),
          ],
        ),
      ) ??
      false;

  Future<void> _openGoogleTakeout() async {
    final launcher = widget.takeoutLauncher ??
        (uri) => launchUrl(uri, mode: LaunchMode.externalApplication);
    try {
      final launched = await launcher(KeepImportService.takeoutKeepUri);
      if (!launched) {
        _notify(
          trOrFallback(
            'keepImport.openTakeoutFailed',
            'Google Takeout bağlantısı açılamadı.',
          ),
          error: true,
        );
      }
    } catch (_) {
      _notify(
        trOrFallback(
          'keepImport.openTakeoutFailed',
          'Google Takeout bağlantısı açılamadı.',
        ),
        error: true,
      );
    }
  }

  Future<List<KeepImportInputFile>?> _defaultPickKeepFiles() async {
    final result = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['zip', 'json'],
    );
    if (result.isEmpty) {
      return null;
    }

    final files = <KeepImportInputFile>[];
    for (final picked in result) {
      final bytes = await picked.readAsBytes();
      if (bytes.isEmpty) {
        continue;
      }
      files.add(KeepImportInputFile(name: picked.name, bytes: bytes));
    }
    return files.isEmpty ? null : files;
  }

  Future<void> _showKeepImportGuideSheet() async {
    final shouldPick = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetContext) {
        return StatefulBuilder(
          builder: (sheetContext, setSheetState) {
            return SafeArea(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Center(
                      child: Container(
                        width: 40,
                        height: 4,
                        margin: const EdgeInsets.only(bottom: 16),
                        decoration: BoxDecoration(
                          color: Colors.grey.shade400,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                    Row(
                      children: [
                        const Icon(
                          Icons.lightbulb_outline,
                          color: Colors.amber,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            trOrFallback(
                              'keepImport.sheetTitle',
                              'Google Keep İçe Aktarma Rehberi',
                            ),
                            style: const TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    _buildGuideStep(
                      title: trOrFallback(
                        'keepImport.step1Title',
                        '1. Google Takeout ile Yedek Al',
                      ),
                      body: trOrFallback(
                        'keepImport.step1Body',
                        'Aşağıdaki buton doğrudan yalnızca Google Keep seçili Takeout sayfasını açar. "Sonraki adım" → "Dışa aktarma oluştur" seçip gelen .zip dosyasını indirin.',
                      ),
                    ),
                    const SizedBox(height: 8),
                    _neumorphicActionButton(
                      key: const Key('keep_sheet_open_takeout_btn'),
                      isPremium: false,
                      onPressed: _openGoogleTakeout,
                      icon: const Icon(Icons.open_in_new),
                      label: trOrFallback(
                        'keepImport.openTakeoutButton',
                        'Google Takeout\'a Git',
                      ),
                      accent: Colors.amber.shade800,
                    ),
                    const SizedBox(height: 16),
                    _buildGuideStep(
                      title: trOrFallback(
                        'keepImport.step2Title',
                        '2. İndirdiğiniz ZIP veya JSON Dosyasını Seçin',
                      ),
                      body: trOrFallback(
                        'keepImport.step2Body',
                        'Takeout .zip arşivini doğrudan seçebilirsiniz (fotoğraf ve ses ekleri otomatik aktarılır) veya tekli/çoklu .json dosyası yükleyebilirsiniz.',
                      ),
                    ),
                    const SizedBox(height: 8),
                    SwitchListTile(
                      key: const Key('keep_include_archived_switch'),
                      contentPadding: EdgeInsets.zero,
                      value: _includeArchivedKeep,
                      onChanged: (value) {
                        setState(() => _includeArchivedKeep = value);
                        setSheetState(() {});
                      },
                      title: Text(
                        trOrFallback(
                          'keepImport.includeArchived',
                          'Arşivli notları da içe aktar',
                        ),
                      ),
                      subtitle: Text(
                        trOrFallback(
                          'keepImport.includeArchivedSubtitle',
                          'Google Keep\'te arşivlediğiniz notlar da dahil edilir (çöp kutusu atlanır).',
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      trOrFallback(
                        'keepImport.inactiveHint',
                        'Aktarılan notlar alarm kurmadan Geçmiş sekmesine eklenir.',
                      ),
                      style: TextStyle(
                        fontSize: 12,
                        color: Colors.grey.shade600,
                      ),
                    ),
                    const SizedBox(height: 16),
                    _neumorphicActionButton(
                      key: const Key('keep_sheet_pick_file_btn'),
                      onPressed: () => Navigator.pop(sheetContext, true),
                      icon: const Icon(Icons.folder_zip_outlined),
                      label: trOrFallback(
                        'keepImport.pickFileButton',
                        'ZIP veya JSON Dosyası Seç',
                      ),
                      accent: Colors.amber.shade800,
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );

    if (shouldPick == true && mounted) {
      await _importGoogleKeep();
    }
  }

  Widget _buildGuideStep({
    required String title,
    required String body,
  }) =>
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
          ),
          const SizedBox(height: 4),
          Text(
            body,
            style: TextStyle(fontSize: 13, color: Colors.grey.shade700),
          ),
        ],
      );

  Future<void> _importGoogleKeep() async {
    final picker = widget.keepFilePicker ?? _defaultPickKeepFiles;
    final files = await picker();
    if (files == null || files.isEmpty) {
      return;
    }

    final fallbackTitle = trOrFallback(
      'keepImport.fallbackTitle',
      'Google Keep Notu',
    );

    try {
      final result = await _keepImport.importFiles(
        files,
        includeArchived: _includeArchivedKeep,
        fallbackTitle: fallbackTitle,
      );

      if (mounted) {
        try {
          await context.read<NoteCubit>().loadNotes(showLoading: false);
        } catch (_) {}
      }

      if (result.importedTotal == 0) {
        final template = trOrFallback(
          'keepImport.importNothingNew',
          'Yeni Keep notu bulunamadı ({skipped} atlandı).',
        );
        _notify(
          template.replaceAll(
            '{skipped}',
            '${result.skipped + result.trashedSkipped + result.archivedSkipped}',
          ),
        );
        return;
      }

      if (result.attachedMedia > 0) {
        final template = trOrFallback(
          'keepImport.importSuccessWithMedia',
          '{added} Keep notu eklendi, {updated} güncellendi, {media} medya eklendi.',
        );
        _notify(
          template
                  .replaceAll('{added}', '${result.added}')
                  .replaceAll('{updated}', '${result.updated}')
                  .replaceAll('{media}', '${result.attachedMedia}') +
              _conflictNotice(result.notificationFallbacks),
        );
      } else {
        final template = trOrFallback(
          'keepImport.importSuccess',
          '{added} Keep notu eklendi, {updated} güncellendi, {skipped} atlandı.',
        );
        _notify(
          template
                  .replaceAll('{added}', '${result.added}')
                  .replaceAll('{updated}', '${result.updated}')
                  .replaceAll('{skipped}', '${result.skipped}') +
              _conflictNotice(result.notificationFallbacks),
        );
      }
    } on KeepImportTooLargeException catch (error) {
      _notify(error.toString(), error: true);
    } on FormatException {
      _notify(
        trOrFallback(
          'keepImport.noValidNotes',
          'Seçilen dosyada geçerli Google Keep notu bulunamadı.',
        ),
        error: true,
      );
    } catch (error) {
      final template = trOrFallback(
        'keepImport.importFailed',
        'Keep içe aktarma başarısız: {error}',
      );
      _notify(template.replaceAll('{error}', '$error'), error: true);
    }
  }

  Widget _card({required Widget child}) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Neumorphic(
          style: NeumorphicStyle(
            depth: 3,
            intensity: 0.55,
            color: Theme.of(context).scaffoldBackgroundColor,
            boxShape: NeumorphicBoxShape.roundRect(BorderRadius.circular(16)),
          ),
          padding: const EdgeInsets.all(14),
          child: child,
        ),
      );

  Widget _neumorphicHeaderIcon(IconData icon, Color accent) {
    return Neumorphic(
      style: NeumorphicStyle(
        depth: 3,
        intensity: 0.70,
        surfaceIntensity: 0.25,
        shape: NeumorphicShape.convex,
        color: Theme.of(context).scaffoldBackgroundColor,
        boxShape: NeumorphicBoxShape.roundRect(BorderRadius.circular(12)),
        border: NeumorphicBorder(
          color: accent.withValues(alpha: 0.25),
          width: 1.0,
        ),
      ),
      child: SizedBox(
        width: 42,
        height: 42,
        child: Center(child: Icon(icon, color: accent, size: 22)),
      ),
    );
  }

  Widget _sectionHeader({
    required IconData icon,
    required Color accent,
    required String title,
    required String subtitle,
  }) {
    return Neumorphic(
      style: NeumorphicStyle(
        depth: 4,
        intensity: 0.60,
        color: Color.alphaBlend(
          accent.withValues(alpha: 0.10),
          Theme.of(context).scaffoldBackgroundColor,
        ),
        boxShape: NeumorphicBoxShape.roundRect(BorderRadius.circular(14)),
      ),
      padding: const EdgeInsets.all(10),
      child: Row(
        children: [
          _neumorphicHeaderIcon(icon, accent),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 16,
                  ),
                ),
                const SizedBox(height: 3),
                Text(subtitle, style: const TextStyle(fontSize: 12)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _neumorphicActionButton({
    Key? key,
    required VoidCallback? onPressed,
    required Icon icon,
    required String label,
    required Color accent,
    bool isPremium = true,
  }) {
    final enabled = onPressed != null;
    final foreground = enabled ? accent : Colors.grey;
    return SizedBox(
      width: double.infinity,
      child: NeumorphicButton(
        key: key,
        onPressed: onPressed,
        style: NeumorphicStyle(
          depth: enabled ? 3 : 0,
          intensity: enabled ? 0.60 : 0.25,
          color: Color.alphaBlend(
            (enabled ? accent : Colors.grey).withValues(alpha: 0.10),
            Theme.of(context).scaffoldBackgroundColor,
          ),
          boxShape: NeumorphicBoxShape.roundRect(
            BorderRadius.circular(10),
          ),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon.icon, color: foreground, size: 19),
            const SizedBox(width: 8),
            Flexible(child: Text(label, textAlign: TextAlign.center)),
            if (isPremium) ...[
              const SizedBox(width: 8),
              const PremiumBadge(),
            ],
          ],
        ),
      ),
    );
  }

  String _conflictNotice(int count) => count == 0
      ? ''
      : ' ${trOrFallback('note.alarmImportConflict', 'Çakışan {count} alarm bildirim olarak ayarlandı.').replaceAll('{count}', '$count')}';

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _card(
          child: Column(
            children: [
              _sectionHeader(
                icon: Icons.ios_share,
                accent: Colors.pinkAccent,
                title: trOrFallback('backup.title', 'Taşınabilir Yedek'),
                subtitle: trOrFallback(
                  'backup.subtitle',
                  'Şifreli yedek medya dosyalarını içerir ve parola gerektirir. Düz JSON medya içermez; yalnızca metin ve alarm bilgilerini içerir.',
                ),
              ),
              const SizedBox(height: 14),
              _neumorphicActionButton(
                key: const Key('backup_encrypted_export_btn'),
                onPressed: _busy ? null : _shareEncryptedBackup,
                icon: const Icon(Icons.lock_outline),
                label: trOrFallback(
                  'backup.encryptedExport',
                  'Şifreli Yedek Oluştur',
                ),
                accent: Colors.pinkAccent,
              ),
              const SizedBox(height: 8),
              _neumorphicActionButton(
                key: const Key('backup_plain_export_btn'),
                onPressed: _busy ? null : _sharePlainJson,
                icon: const Icon(Icons.data_object),
                label: trOrFallback(
                  'backup.plainExport',
                  'Şifresiz yedek oluştur',
                ),
                accent: Colors.pinkAccent,
              ),
              const SizedBox(height: 8),
              _neumorphicActionButton(
                key: const Key('backup_restore_btn'),
                onPressed: _busy ? null : _restoreBackup,
                icon: const Icon(Icons.restore),
                label: trOrFallback('backup.restore', 'Yedek Yükle'),
                accent: Colors.pinkAccent,
              ),
            ],
          ),
        ),
        _card(
          child: Column(
            children: [
              _sectionHeader(
                icon: Icons.lightbulb_outline,
                accent: Colors.amber.shade800,
                title: trOrFallback(
                  'keepImport.title',
                  'Google Keep\'ten İçe Aktar',
                ),
                subtitle: trOrFallback(
                  'keepImport.subtitle',
                  'Google Takeout (.zip) veya .json dosyasından Keep notlarınızı ve ekli medyaları aktarın.',
                ),
              ),
              const SizedBox(height: 14),
              _neumorphicActionButton(
                key: const Key('keep_import_guide_btn'),
                onPressed:
                    _busy ? null : () => _runPremium(_showKeepImportGuideSheet),
                icon: const Icon(Icons.folder_zip_outlined),
                label: trOrFallback(
                  'keepImport.importButton',
                  'Keep Yedeği Yükle',
                ),
                accent: Colors.amber.shade800,
              ),
              const SizedBox(height: 8),
              _neumorphicActionButton(
                key: const Key('keep_open_takeout_btn'),
                isPremium: false,
                onPressed: _busy ? null : _openGoogleTakeout,
                icon: const Icon(Icons.open_in_new),
                label: trOrFallback(
                  'keepImport.openTakeoutButton',
                  'Google Takeout\'a Git',
                ),
                accent: Colors.amber.shade800,
              ),
            ],
          ),
        ),
      ],
    );
  }
}
