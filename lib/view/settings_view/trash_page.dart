import 'package:clock_analog/core/logger.dart';
import 'package:clock_analog/model/trashed_note.dart';
import 'package:clock_analog/model/note_model.dart';
import 'package:clock_analog/services/trash_preferences.dart';
import 'package:clock_analog/utils/localization_utils.dart';
import 'package:clock_analog/view/common_widget/neumorphic_controls.dart';
import 'package:clock_analog/view/settings_view/settings_card.dart';
import 'package:clock_analog/view_model/bloc/note_bloc/note_cubit.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_neumorphic_plus/flutter_neumorphic.dart';
import 'package:intl/intl.dart';

class TrashPage extends StatefulWidget {
  const TrashPage({super.key, this.cubit, this.preferences});
  final NoteCubit? cubit;
  final TrashPreferences? preferences;

  @override
  State<TrashPage> createState() => _TrashPageState();
}

class _TrashPageState extends State<TrashPage> {
  late final NoteCubit _cubit = widget.cubit ?? context.read<NoteCubit>();
  late final TrashPreferences _preferences =
      widget.preferences ?? TrashPreferences();
  List<TrashedNote>? _entries;
  bool _loading = true;
  bool _busy = false;
  bool _enabled = true;

  String t(String key, String fallback) => trOrFallback(key, fallback);

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final enabled = await _preferences.enabled;
    if (!mounted) return;
    try {
      final entries = await _cubit.getTrashedNotes();
      if (mounted) {
        setState(() {
          _enabled = enabled;
          _entries = List<TrashedNote>.of(entries);
          _loading = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _enabled = enabled;
          _entries = null;
          _loading = false;
        });
      }
    }
  }

  Future<bool> _confirm(String title, String body) async =>
      await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
                title: Text(title),
                content: Text(body),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(context, false),
                      child: Text(t('picker.cancel', 'İptal'))),
                  FilledButton(
                      onPressed: () => Navigator.pop(context, true),
                      child: Text(t('trash.confirm', 'Onayla')))
                ],
              )) ??
      false;

  Future<void> _restore(TrashedNote entry) async {
    if (_busy ||
        !(_entries?.any((item) => item.note.id == entry.note.id) ?? false)) {
      return;
    }
    setState(() => _busy = true);
    try {
      if (await _cubit.restoreTrashedNote(entry.note.id)) {
        if (mounted) {
          setState(() => _entries =
              _entries?.where((e) => e.note.id != entry.note.id).toList());
          final states = _cubit.notes
              .where((note) => note.id == entry.note.id)
              .map((note) => note.alarmSyncState);
          final state = states.isEmpty ? AlarmSyncState.ready : states.first;
          if (state == AlarmSyncState.error) {
            _snack(
                t('trash.restore_error',
                    'Not geri yüklendi; alarm kurulamadı. Not listesinden yeniden deneyin.'),
                error: true);
          } else if (state != AlarmSyncState.ready) {
            _snack(t('trash.restore_pending',
                'Not geri yüklendi; alarm kurulumu sürüyor.'));
          } else {
            _snack(t('trash.restored', 'Not geri yüklendi.'));
          }
        }
      } else if (mounted) {
        _snack(
            _cubit.state is NoteMinuteConflict
                ? t('note.alarmMinuteBusy', 'Bu dakikada başka bir alarm var.')
                : t('trash.failed', 'İşlem başarısız.'),
            error: true);
      }
    } catch (error, stackTrace) {
      AppLogger.error('Failed to restore trashed note', error, stackTrace);
      if (mounted) _snack(t('trash.failed', 'İşlem başarısız.'), error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _delete(TrashedNote entry) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      if (!await _confirm(t('trash.delete_title', 'Kalıcı olarak sil?'),
          t('trash.delete_body', 'Bu not geri alınamaz.'))) {
        return;
      }
      final count = await _cubit.permanentlyDeleteTrashedNote(entry.note.id);
      if (mounted && count > 0) {
        setState(() => _entries =
            _entries?.where((e) => e.note.id != entry.note.id).toList());
        _snack(t('trash.deleted', 'Not kalıcı olarak silindi.'));
      } else if (mounted) {
        _snack(t('trash.failed', 'İşlem başarısız.'), error: true);
      }
    } catch (error, stackTrace) {
      AppLogger.error(
          'Failed to permanently delete trashed note', error, stackTrace);
      if (mounted) _snack(t('trash.failed', 'İşlem başarısız.'), error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _empty() async {
    if (_busy || (_entries?.isEmpty ?? true)) return;
    setState(() => _busy = true);
    try {
      if (!await _confirm(t('trash.empty_title', 'Çöp kutusunu boşalt?'),
          t('trash.empty_body', 'Tüm notlar kalıcı olarak silinecek.'))) {
        return;
      }
      await _cubit.emptyTrash();
      if (mounted) {
        setState(() => _entries = []);
        _snack(t('trash.emptied', 'Çöp kutusu boşaltıldı.'));
      }
    } catch (error, stackTrace) {
      AppLogger.error('Failed to empty trash', error, stackTrace);
      if (mounted) _snack(t('trash.failed', 'İşlem başarısız.'), error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _toggle(bool value) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      if (!value &&
          !await _confirm(
              t('trash.disable_title', 'Çöp kutusunu kapat?'),
              t('trash.disable_body',
                  'Yeni silinen notlar kalıcı olarak silinecek. Mevcut notlar korunur.'))) {
        return;
      }
      await _preferences.setEnabled(value);
      if (mounted) setState(() => _enabled = value);
    } catch (error, stackTrace) {
      AppLogger.error('Failed to toggle trash preference', error, stackTrace);
      if (mounted) _snack(t('trash.failed', 'İşlem başarısız.'), error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _snack(String text, {bool error = false}) {
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(text), backgroundColor: error ? Colors.red : null));
    }
  }

  Widget _entryAction({
    required IconData icon,
    required String label,
    required VoidCallback onPressed,
    bool destructive = false,
  }) {
    final theme = Theme.of(context);
    final surface = theme.scaffoldBackgroundColor;
    final foreground = _busy
        ? theme.disabledColor
        : destructive
            ? theme.colorScheme.error
            : theme.colorScheme.onSurface;
    return NeumorphicButton(
      onPressed: _busy ? null : onPressed,
      style: NeumorphicStyle(
        color: destructive
            ? Color.alphaBlend(foreground.withValues(alpha: 0.10), surface)
            : surface,
        depth: _busy ? 0 : 2,
        intensity: 0.55,
        boxShape: NeumorphicBoxShape.roundRect(BorderRadius.circular(10)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          NeumorphicIconBadge(
            icon: icon,
            iconColor: foreground,
            size: 22,
            iconSize: 15,
            depth: _busy ? 0 : 2,
          ),
          const SizedBox(width: 8),
          Flexible(child: Text(label, style: TextStyle(color: foreground))),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(t('trash.title', 'Çöp kutusu')), actions: [
          IconButton(
              tooltip: t('trash.empty_action', 'Çöp kutusunu boşalt'),
              onPressed: _busy ? null : _empty,
              icon: const NeumorphicIconBadge(icon: Icons.delete_sweep))
        ]),
        body: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: SettingsCard(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: SwitchListTile(
                title: Text(t('trash.enabled', 'Çöp kutusunu kullan')),
                subtitle: Text(t(
                    'trash.enabled_hint', 'Yeni silinen notları 30 gün sakla')),
                value: _enabled,
                onChanged: _loading || _busy ? null : _toggle,
              ),
            ),
          ),
          Expanded(child: _body())
        ]),
      );

  Widget _body() {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_entries == null) {
      return Center(child: Text(t('trash.error', 'Çöp kutusu yüklenemedi.')));
    }
    if (_entries!.isEmpty) {
      return Center(child: Text(t('trash.empty', 'Çöp kutusu boş.')));
    }
    final theme = Theme.of(context);
    return ListView.separated(
        padding: const EdgeInsets.all(16),
        separatorBuilder: (_, __) => const SizedBox(height: 12),
        itemCount: _entries!.length,
        itemBuilder: (_, i) {
          final e = _entries![i];
          final dateFormat =
              DateFormat.yMd(Localizations.localeOf(context).toLanguageTag())
                  .add_Hm();
          return SettingsCard(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                Text(e.note.title, style: theme.textTheme.titleMedium),
                const SizedBox(height: 4),
                Text(
                    '${t('trash.deleted_at', 'Silindi')}: ${dateFormat.format(e.deletedAt.toLocal())}'),
                Text(
                    '${t('trash.expires_at', 'Son geçerlilik')}: ${dateFormat.format(e.expiresAt.toLocal())}'),
                const SizedBox(height: 8),
                Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: Wrap(
                    alignment: WrapAlignment.end,
                    spacing: 8,
                    runSpacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      _entryAction(
                        icon: Icons.restore_rounded,
                        label: t('trash.restore', 'Geri yükle'),
                        onPressed: () => _restore(e),
                      ),
                      _entryAction(
                        icon: Icons.delete_forever_outlined,
                        label: t('trash.permanent_delete', 'Kalıcı sil'),
                        onPressed: () => _delete(e),
                        destructive: true,
                      ),
                    ],
                  ),
                ),
              ]));
        });
  }
}
