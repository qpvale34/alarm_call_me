import 'dart:ui' as ui show TextDirection;

import 'package:clock_analog/services/premium_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:clock_analog/view/common_widget/neumorphic_controls.dart';
import 'package:clock_analog/view/common_widget/premium_badge.dart';
import 'package:flutter_neumorphic_plus/flutter_neumorphic.dart';
import 'package:flutter_test/flutter_test.dart';

const _testOwnerCode = 'owner-code-test-fixture';

void main() {
  testWidgets('corner badge preserves icon size and passes taps to the feature',
      (tester) async {
    var taps = 0;
    await tester.pumpWidget(NeumorphicTheme(
      child: MaterialApp(
          home: Scaffold(
              body: Center(
        child: NeumorphicIconButton(
          buttonKey: const Key('paid'),
          icon: Icons.share_rounded,
          isPremium: true,
          onPressed: () => taps++,
        ),
      ))),
    ));
    final button = find.byKey(const Key('paid'));
    expect(tester.getSize(button), const Size(36, 36));
    expect(tester.getSize(find.byType(PremiumMarker)), const Size(36, 36));
    final badge = tester.getRect(find.byType(PremiumBadge));
    final target = tester.getRect(button);
    expect(target.contains(badge.center), isTrue);
    await tester.tapAt(badge.center);
    await tester.pumpAndSettle();
    expect(taps, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('only paid controls receive a marker', (tester) async {
    await tester.pumpWidget(NeumorphicTheme(
        child: MaterialApp(
      home: Scaffold(
          body: Row(children: [
        NeumorphicIconButton(icon: Icons.edit_note, onPressed: () {}),
        NeumorphicIconButton(
            icon: Icons.edit_calendar, isPremium: true, onPressed: () {}),
      ])),
    )));
    expect(find.byType(PremiumMarker), findsOneWidget);
    expect(find.byType(PremiumBadge), findsOneWidget);
  });

  testWidgets('label and corner badge fit narrow RTL and large text',
      (tester) async {
    await tester.pumpWidget(NeumorphicTheme(
        child: MaterialApp(
      home: Scaffold(
          body: Directionality(
        textDirection: ui.TextDirection.rtl,
        child: MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(2)),
          child: Center(
              child: SizedBox(
                  width: 130,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const PremiumLabel(
                          child: Text('ميزة بريميوم',
                              maxLines: 1, overflow: TextOverflow.ellipsis)),
                      PremiumMarker(
                          child: SizedBox.square(
                              dimension: 36,
                              child: IconButton(
                                onPressed: () {},
                                icon: const Icon(Icons.palette),
                              ))),
                    ],
                  ))),
        ),
      )),
    )));
    final marker = tester.getRect(find.byType(PremiumMarker));
    final badge = tester.getRect(find.byType(PremiumBadge).last);
    expect(badge.left, marker.left);
    expect(tester.takeException(), isNull);
  });

  testWidgets('unlock hides every badge style and keeps controls usable',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final service = PremiumService(
      ownerCode: _testOwnerCode,
      publishEntitlement: (_) async {},
    );
    addTearDown(service.dispose);
    final semantics = tester.ensureSemantics();
    var taps = 0;
    await tester.pumpWidget(NeumorphicTheme(
        child: MaterialApp(
            home: Scaffold(
      body: Column(mainAxisSize: MainAxisSize.min, children: [
        PremiumBadge(service: service),
        PremiumLabel(service: service, child: const Text('Feature label')),
        PremiumMarker(
            service: service,
            child: SizedBox.square(
              dimension: 36,
              child: IconButton(
                  key: const Key('premium_control'),
                  onPressed: () => taps++,
                  icon: const Icon(Icons.share)),
            )),
      ]),
    ))));
    expect(find.byIcon(Icons.workspace_premium_rounded), findsNWidgets(3));
    final labelWidth = tester.getSize(find.byType(PremiumLabel)).width;
    await service.unlockWithOwnerCode(_testOwnerCode);
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.workspace_premium_rounded), findsNothing);
    expect(find.byTooltip('premium.badgeLabel'), findsNothing);
    expect(find.bySemanticsLabel('premium.badgeLabel'), findsNothing);
    expect(
        tester.getSize(find.byType(PremiumLabel)).width, lessThan(labelWidth));
    expect(tester.getSize(find.byType(PremiumMarker)), const Size(36, 36));
    await tester.tap(find.byKey(const Key('premium_control')));
    await tester.pumpAndSettle();
    expect(taps, 1);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    semantics.dispose();
  });

  testWidgets('saved Premium entitlement hides badges after loading',
      (tester) async {
    SharedPreferences.setMockInitialValues({'premium_unlocked': true});
    final service = PremiumService(publishEntitlement: (_) async {});
    addTearDown(service.dispose);
    await tester.pumpWidget(NeumorphicTheme(
        child: MaterialApp(
            home: Scaffold(
      body: PremiumLabel(service: service, child: const Text('Paid feature')),
    ))));
    await service.initialize();
    await tester.pumpAndSettle();
    expect(find.text('Paid feature'), findsOneWidget);
    expect(find.byIcon(Icons.workspace_premium_rounded), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
