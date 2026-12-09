import 'package:clock_analog/services/app_cleanup_service.dart';
import 'package:clock_analog/utils/localization_utils.dart';
import 'package:clock_analog/view/settings_view/settings_card.dart';
import 'package:clock_analog/view_model/bloc/note_bloc/note_cubit.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_neumorphic_plus/flutter_neumorphic.dart';

/// Confirm and permanently delete all notes.
class DataCleanupPage extends StatefulWidget {
  final AppCleanupService? cleanupService;
  final NoteCubit? noteCubit;

  const DataCleanupPage({super.key, this.cleanupService, this.noteCubit});

  @override
  State<DataCleanupPage> createState() => _DataCleanupPageState();
}

class _DataCleanupPageState extends State<DataCleanupPage> {
  late final AppCleanupService _cleanupService =
      widget.cleanupService ?? AppCleanupService();

  bool _busy = false;
  int? _noteCount;

  NoteCubit? _resolveNoteCubit() {
    if (widget.noteCubit != null) return widget.noteCubit;
    try {
      return context.read<NoteCubit>();
    } catch (_) {
      return null;
    }
  }

  @override
  void initState() {
    super.initState();
    _noteCount = _resolveNoteCubit()?.notes.length;
  }

  Future<bool> _confirm() async {
    final title = trOrFallback(
      'dataCleanup.confirmTitle',
      'Silme işlemini onayla',
    );
    final consequence = trOrFallback(
      'dataCleanup.notesConsequence',
      'Tüm notlar ve bunlara ait alarm kayıtları silinecek. Bu işlem geri alınamaz.',
    );
    final result = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        key: const Key('cleanup_confirm_dialog'),
        title: Text(title),
        content: Text(consequence),
        actions: [
          TextButton(
            key: const Key('cleanup_cancel_btn'),
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(trOrFallback('picker.cancel', 'İptal')),
          ),
          TextButton(
            key: const Key('cleanup_confirm_delete_btn'),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(trOrFallback('note.delete', 'Sil')),
          ),
        ],
      ),
    );
    return result == true;
  }

  Future<void> _runCleanup() async {
    if (_busy) return;
    setState(() => _busy = true);
    final confirmed = await _confirm();
    if (!confirmed) {
      if (mounted) setState(() => _busy = false);
      return;
    }
    if (!mounted) return;

    CleanupResult result;
    try {
      final noteCubit = _resolveNoteCubit();
      if (noteCubit == null) {
        throw StateError(
          trOrFallback(
            'dataCleanup.notesUnavailable',
            'Not temizleme servisi kullanılamıyor.',
          ),
        );
      }
      result = await _cleanupService.deleteAllNotes(noteCubit);
    } catch (error) {
      if (mounted) {
        setState(() => _busy = false);
        _showMessage(
          trOrFallback(
            'dataCleanup.failed',
            'Temizleme başarısız: {error}',
          ).replaceAll('{error}', '$error'),
          error: true,
        );
      }
      return;
    }

    if (!mounted) return;
    setState(() {
      _busy = false;
      _noteCount = _resolveNoteCubit()?.notes.length;
    });
    final isPartial = result.failedCount > 0;
    final template = isPartial
        ? trOrFallback(
            'dataCleanup.notesPartial',
            'Kısmi temizlik: {deleted} silindi, {failed} başarısız.',
          )
        : trOrFallback('dataCleanup.notesSuccess', '{count} öğe silindi.');
    _showMessage(
      template
              .replaceAll('{count}', '${result.deletedCount}')
              .replaceAll('{deleted}', '${result.deletedCount}')
              .replaceAll('{failed}', '${result.failedCount}') +
          (result.errors.isEmpty ? '' : ' ${result.errors.join(' • ')}'),
      error: isPartial,
    );
  }

  void _showMessage(String message, {required bool error}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          backgroundColor: error ? Colors.deepOrange : Colors.green.shade700,
        ),
      );
  }

  Widget _actionButton() {
    final theme = Theme.of(context);
    final accent = theme.colorScheme.error;
    final foreground = _busy ? theme.disabledColor : accent;
    return SizedBox(
      width: double.infinity,
      child: NeumorphicButton(
        key: const Key('cleanup_delete_notes_btn'),
        onPressed: _busy ? null : _runCleanup,
        style: NeumorphicStyle(
          depth: _busy ? 0 : 3,
          intensity: _busy ? 0.25 : 0.60,
          color: Color.alphaBlend(
            foreground.withValues(alpha: 0.10),
            theme.scaffoldBackgroundColor,
          ),
          boxShape: NeumorphicBoxShape.roundRect(BorderRadius.circular(10)),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (_busy)
              SizedBox(
                width: 19,
                height: 19,
                child: CircularProgressIndicator(strokeWidth: 2, color: accent),
              )
            else
              Icon(Icons.delete_sweep_rounded, color: foreground, size: 19),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                trOrFallback('dataCleanup.deleteNotes', 'Tüm notları sil'),
                textAlign: TextAlign.center,
                style: _busy ? TextStyle(color: theme.disabledColor) : null,
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final bg = theme.scaffoldBackgroundColor;
    return Scaffold(
      backgroundColor: bg,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          key: const Key('settings_subpage_back_btn'),
          tooltip: MaterialLocalizations.of(context).backButtonTooltip,
          icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 20),
          onPressed: () => Navigator.pop(context),
        ),
        titleSpacing: 0,
        title: Row(
          children: [
            Neumorphic(
              key: const Key('settings_subpage_header_icon'),
              style: NeumorphicStyle(
                depth: 3,
                intensity: 0.70,
                surfaceIntensity: 0.25,
                shape: NeumorphicShape.convex,
                color: bg,
                boxShape: NeumorphicBoxShape.roundRect(
                  BorderRadius.circular(11),
                ),
                border: NeumorphicBorder(
                  color: Colors.deepOrange.withValues(alpha: 0.24),
                  width: 1.0,
                ),
              ),
              child: const SizedBox(
                width: 36,
                height: 36,
                child: Center(
                  child: Icon(
                    Icons.delete_sweep_rounded,
                    size: 19,
                    color: Colors.deepOrange,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                trOrFallback('dataCleanup.title', 'Veri Temizleme'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
          children: [
            SettingsCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    trOrFallback(
                      'dataCleanup.subtitle',
                      'Kalıcı veri işlemleri',
                    ),
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  if (_noteCount != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      trOrFallback(
                        'dataCleanup.notesCount',
                        'Not sayısı: {count}',
                      ).replaceAll('{count}', '$_noteCount'),
                    ),
                  ],
                  const SizedBox(height: 16),
                  _actionButton(),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
