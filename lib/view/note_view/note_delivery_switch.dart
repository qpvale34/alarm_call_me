import 'package:clock_analog/model/note_model.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

class NoteDeliverySwitch extends StatelessWidget {
  const NoteDeliverySwitch({
    super.key,
    required this.mode,
    required this.onChanged,
    this.compact = false,
  });

  final NoteDeliveryMode mode;
  final ValueChanged<NoteDeliveryMode> onChanged;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final isCall = mode == NoteDeliveryMode.call;
    final theme = Theme.of(context);
    final label =
        (isCall ? 'note.deliveryCall' : 'note.deliveryNotification').tr();
    final toggle = Switch(
      value: isCall,
      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
      onChanged: (value) => onChanged(
        value ? NoteDeliveryMode.call : NoteDeliveryMode.notification,
      ),
    );
    return MergeSemantics(
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.labelLarge,
            ),
          ),
          if (compact)
            Transform.scale(
              scale: 0.85,
              transformHitTests: false,
              child: toggle,
            )
          else
            toggle,
        ],
      ),
    );
  }
}
