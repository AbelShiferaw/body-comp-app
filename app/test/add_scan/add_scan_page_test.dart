import 'package:app_auth/app_auth.dart';
import 'package:app_core/app_core.dart';
import 'package:app_scans/app_scans.dart';
import 'package:body_comp/add_scan/add_scan_page.dart';
import 'package:body_comp/home/home_page.dart';
import 'package:body_comp/profile/domain/profile.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/fake_sync.dart';
import '../helpers/pump_app.dart';

void main() {
  const user = AuthUser(id: 'u1', email: 'a@b.co');

  Future<FakeDexa> open(WidgetTester tester, {Profile? profile}) async {
    final dexa = FakeDexa();
    await tester.pumpApp(user: user, dexa: dexa, profile: profile);
    await tester.tap(find.byKey(const Key('home_add_manual')));
    await tester.pumpAndSettle();
    expect(find.byType(AddScanPage), findsOne);
    return dexa;
  }

  Future<void> type(WidgetTester tester, String key, String text) =>
      tester.enterText(find.byKey(Key(key)), text);

  Future<void> save(WidgetTester tester) async {
    await tester.scrollUntilVisible(
      find.byKey(const Key('add_scan_save')),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.byKey(const Key('add_scan_save')));
    await tester.pumpAndSettle();
  }

  for (final brightness in Brightness.values) {
    testWidgets('saves totals in pounds as kilograms (${brightness.name})', (
      tester,
    ) async {
      tester.platformDispatcher.platformBrightnessTestValue = brightness;
      addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
      final dexa = await open(tester);
      expect(find.text('lb'), findsWidgets);

      await type(tester, 'add_scan_weight', '154.3');
      await type(tester, 'add_scan_body_fat', '9.6');
      await type(tester, 'add_scan_lean', '133.2');
      // No consent on record: the box must be ticked first.
      await save(tester);
      expect(find.text('Tick the box to continue.'), findsOne);
      expect(dexa.manual.entries, isEmpty);

      await tester.tap(find.byKey(const Key('add_scan_consent')));
      await save(tester);
      expect(dexa.consents.granted, contains(ConsentKind.healthData));
      final entry = dexa.manual.entries.single;
      expect(entry.weightKg, closeTo(70, 0.05));
      expect(entry.leanKg, closeTo(60.42, 0.01));
      expect(entry.bodyFatPct, 9.6);
      expect(entry.boneKg, isNull);
      expect(entry.regions, isEmpty);
      expect(find.byType(HomePage), findsOne);
      expect(find.text('Scan saved'), findsOne);
    });
  }

  testWidgets('metric profiles type kilograms', (tester) async {
    final dexa = await open(
      tester,
      profile: completeProfile.copyWith(units: Units.metric),
    );
    await type(tester, 'add_scan_weight', '70');
    await type(tester, 'add_scan_body_fat', '10');
    await type(tester, 'add_scan_lean', '60,5');
    await type(tester, 'add_scan_bone', '3');
    await tester.tap(find.byKey(const Key('add_scan_consent')));
    await save(tester);
    final entry = dexa.manual.entries.single;
    expect(entry.weightKg, 70);
    expect(entry.leanKg, 60.5);
    expect(entry.boneKg, 3);
  });

  testWidgets('says what is wrong before saving', (tester) async {
    final dexa = await open(tester);
    await save(tester);
    expect(find.text('Enter a number'), findsNWidgets(3));

    await type(tester, 'add_scan_weight', '154');
    await type(tester, 'add_scan_body_fat', '10');
    await type(tester, 'add_scan_lean', '150');
    await tester.tap(find.byKey(const Key('add_scan_consent')));
    await save(tester);
    expect(find.byKey(const Key('add_scan_error')), findsOne);
    expect(find.textContaining('Fat and lean together'), findsOne);

    await type(tester, 'add_scan_lean', '133');
    await tester.tap(find.byKey(const Key('add_scan_regions')));
    await tester.pumpAndSettle();
    await type(tester, 'add_scan_trunk_lean', '60');
    await save(tester);
    expect(find.textContaining('Fill in every region'), findsOne);
    expect(dexa.manual.entries, isEmpty);
  });

  testWidgets('a server refusal reads as plain words', (tester) async {
    final dexa = await open(tester);
    dexa.manual.error = const ValidationException(
      'refused',
      code: ManualScanErrors.invalidEntry,
    );
    await type(tester, 'add_scan_weight', '154');
    await type(tester, 'add_scan_body_fat', '10');
    await type(tester, 'add_scan_lean', '133');
    await tester.tap(find.byKey(const Key('add_scan_consent')));
    await save(tester);
    expect(find.textContaining("These numbers don't add up"), findsOne);
    expect(find.byType(AddScanPage), findsOne);
  });
}
