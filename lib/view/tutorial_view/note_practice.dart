import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

enum NoteTask { create, delete, selection, link, images, quick }

/// All edits, shares and deletions stay inside the exercise.
class NotePractice extends StatefulWidget {
  const NotePractice({
    super.key,
    required this.task,
    required this.sample,
    required this.onComplete,
  });
  final NoteTask task;
  final String sample;
  final ValueChanged<String> onComplete;

  @override
  State<NotePractice> createState() => _NotePracticeState();
}

class _NotePracticeState extends State<NotePractice> {
  final _selected = <int>{};
  String _text = '';
  bool _started = false;
  bool _preview = false;

  Widget _action(String key, IconData icon, String label, VoidCallback? tap) =>
      FilledButton.icon(
        key: Key('practice_$key'),
        icon: Icon(icon),
        label: Text(label.tr()),
        onPressed: tap,
      );

  Widget _images({bool preview = false}) {
    return Wrap(
      spacing: 10,
      runSpacing: 10,
      alignment: WrapAlignment.center,
      children: [
        for (int i = 0; i < 2; i++)
          if (!preview || _selected.contains(i))
            Semantics(
              label: 'tutorial.photo'.tr(args: ['${i + 1}']),
              selected: _selected.contains(i),
              child: InkWell(
                key: Key('practice_image_$i'),
                onTap: preview
                    ? null
                    : () => setState(() {
                          if (!_selected.add(i)) _selected.remove(i);
                        }),
                child: Stack(children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(14),
                    child: Image.asset(
                        'assets/images/${i == 0 ? 'teacher' : 'doctor'}.webp',
                        width: 92,
                        height: 92,
                        fit: BoxFit.cover,
                        cacheWidth: 224),
                  ),
                  if (!preview && _selected.contains(i))
                    const CircleAvatar(
                        radius: 14,
                        backgroundColor: Colors.teal,
                        child:
                            Icon(Icons.check, color: Colors.white, size: 20)),
                ]),
              ),
            ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final task = widget.task;
    final title = Theme.of(context).textTheme.titleMedium;
    final example = switch (task) {
      NoteTask.link => 'tutorial.url'.tr(),
      NoteTask.selection => 'tutorial.sentence'.tr(),
      NoteTask.quick => 'tutorial.timedNote'.tr(),
      _ => widget.sample,
    };
    final save = _action('save', Icons.add_alarm_rounded, 'quickNote.save',
        () => widget.onComplete(example));
    if (task == NoteTask.create) {
      if (!_started) {
        return Center(
            child: IconButton.filled(
          key: const Key('practice_new'),
          tooltip: 'note.newTitle'.tr(),
          style: IconButton.styleFrom(backgroundColor: Colors.pinkAccent),
          icon: const Icon(Icons.add, size: 32),
          onPressed: () => setState(() => _started = true),
        ));
      }
      return Column(children: [
        TextField(
          key: const Key('practice_text'),
          maxLength: 60,
          decoration: InputDecoration(
              labelText: 'note.content'.tr(),
              hintText: example,
              border: const OutlineInputBorder()),
          onChanged: (value) => setState(() => _text = value.trim()),
        ),
        _action('save', Icons.check_rounded, 'note.save',
            _text.isEmpty ? null : () => widget.onComplete(_text)),
      ]);
    }
    if (task == NoteTask.delete) {
      return Column(children: [
        ListTile(
          contentPadding: EdgeInsets.zero,
          title:
              Text(widget.sample, maxLines: 2, overflow: TextOverflow.ellipsis),
          trailing: IconButton.filledTonal(
            key: const Key('practice_delete'),
            tooltip: 'note.delete'.tr(),
            icon: const Icon(Icons.delete_outline_rounded, color: Colors.red),
            onPressed: () => setState(() => _started = true),
          ),
        ),
        if (_started) ...[
          Text('note.deleteTitle'.tr()),
          Wrap(alignment: WrapAlignment.center, children: [
            TextButton(
                onPressed: () => setState(() => _started = false),
                child: Text('picker.cancel'.tr())),
            _action('confirm', Icons.delete_outline_rounded, 'note.delete',
                () => widget.onComplete('')),
          ]),
        ],
      ]);
    }

    if (task == NoteTask.quick || _preview) {
      return Column(children: [
        Text('quickNote.title'.tr(), style: title),
        const SizedBox(height: 16),
        if (task == NoteTask.images)
          _images(preview: true)
        else if (task == NoteTask.quick && !_started)
          ActionChip(
            key: const Key('practice_time'),
            avatar: const Icon(Icons.schedule),
            label: Text(example, maxLines: 3),
            onPressed: () => setState(() => _started = true),
          )
        else
          Text(example),
        if (task == NoteTask.quick && _started)
          ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.schedule),
              title: Text('quickNote.preview'.tr()),
              subtitle: Text('tutorial.tomorrow'.tr())),
        const SizedBox(height: 16),
        if (task != NoteTask.quick || _started) save,
      ]);
    }
    final selection = task == NoteTask.selection;
    return Column(children: [
      if (selection)
        InkWell(
          key: const Key('practice_selection'),
          onLongPress: () => setState(() => _started = true),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 18),
            child: Text(example,
                style: title?.copyWith(
                  color: _started ? Colors.black87 : null,
                  backgroundColor: _started ? Colors.blue.shade100 : null,
                )),
          ),
        )
      else if (task == NoteTask.images)
        _images()
      else
        Text(example,
            style: const TextStyle(
                color: Colors.blue, decoration: TextDecoration.underline)),
      const SizedBox(height: 16),
      if (_started)
        _action('target', Icons.speed_rounded, 'tutorial.target',
            () => setState(() => _preview = true))
      else if (!selection)
        _action(
            'share',
            Icons.share_rounded,
            'share.button',
            task == NoteTask.images && _selected.isEmpty
                ? null
                : () => setState(() => _started = true)),
    ]);
  }
}
