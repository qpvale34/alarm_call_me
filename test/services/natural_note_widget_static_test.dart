import 'dart:io';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('independent natural note widget has canonical native wiring', () {
    final provider = File(
      'android/app/src/main/kotlin/com/notecaller/app/NaturalNoteWidgetProvider.kt',
    ).readAsStringSync();
    final manifest =
        File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
    final layout = File(
      'android/app/src/main/res/layout/natural_note_widget_layout.xml',
    ).readAsStringSync();
    final info = File(
      'android/app/src/main/res/xml/natural_note_widget_info.xml',
    ).readAsStringSync();
    expect(provider, contains('notecaller://natural_note'));
    expect(provider, contains('natural_note_widget_button'));
    expect(manifest, contains('.NaturalNoteWidgetProvider'));
    expect(manifest, contains('android:host="natural_note"'));
    expect(layout, contains('@string/natural_note_widget_label'));
    expect(layout, contains('@drawable/quick_note_art'));
    expect(layout, contains('android:scaleType="fitCenter"'));
    expect(layout, isNot(contains('android:background=')));
    expect(layout, isNot(contains('widget_neumorphic_border')));
    expect(layout, isNot(contains('btn_quick_action_circle')));
    expect(layout, isNot(contains('<TextView')));
    expect(layout, isNot(contains('android:text=')));
    expect(
      layout,
      contains(
        'android:contentDescription="@string/natural_note_widget_description"',
      ),
    );
    expect(info, contains('android:minWidth="40dp"'));
    expect(
        info,
        contains(
            'android:configure="com.notecaller.app.HomeWidgetSetupActivity"'));
    expect(
        provider,
        isNot(contains(
            'setOnClickPendingIntent(R.id.natural_note_widget_icon, open)')));
    expect(
        provider,
        contains(
            'setOnClickPendingIntent(R.id.natural_note_widget_button, open)'));
    expect(info, contains('android:minHeight="40dp"'));
    expect(info, contains('android:minResizeWidth="40dp"'));
    expect(info, contains('android:minResizeHeight="40dp"'));
    expect(info, contains('android:targetCellWidth="1"'));
    expect(info, contains('android:targetCellHeight="1"'));
    expect(info, contains('android:resizeMode="horizontal|vertical"'));
  });
}
