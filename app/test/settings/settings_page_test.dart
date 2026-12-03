import 'package:app_auth/app_auth.dart';
import 'package:body_comp/profile/domain/profile.dart';
import 'package:body_mapping/fixtures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/pump_app.dart';

void main() {
  const user = AuthUser(id: 'u1', email: 'a@b.co');

  Future<void> openProfile(WidgetTester tester) async {
    await tester.tap(find.byKey(const Key('tab_profile')));
    await tester.pumpAndSettle();
  }

  testWidgets('units default to pounds and switch to kg', (tester) async {
    final fakes = await tester.pumpApp(user: user, scans: sampleTimeline);
    await openProfile(tester);
    expect(find.text('lb · ft/in'), findsOne);
    // One units switch: the height field has none of its own here.
    expect(find.byKey(const Key('profile_units')), findsNothing);

    await tester.tap(find.text('kg · cm'));
    await tester.pumpAndSettle();
    expect(fakes.profiles.saved.last.units, Units.metric);
    // The height field follows the setting.
    expect(find.byKey(const Key('profile_heightCm')), findsOne);

    await tester.tap(find.byKey(const Key('tab_body')));
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byKey(const Key('home_lean')),
        matching: find.textContaining('kg', findRichText: true),
      ),
      findsWidgets,
    );
  });

  testWidgets('switching units keeps unsaved profile edits', (tester) async {
    await tester.pumpApp(user: user, scans: sampleTimeline);
    await openProfile(tester);
    await tester.enterText(find.byKey(const Key('profile_birthYear')), '1990');
    await tester.enterText(find.byKey(const Key('profile_heightFeet')), '6');
    await tester.enterText(find.byKey(const Key('profile_heightInches')), '0');

    await tester.tap(find.text('kg · cm'));
    await tester.pumpAndSettle();

    expect(find.widgetWithText(TextField, '1990'), findsOne);
    // 6 ft 0 in, converted in place.
    expect(
      find.descendant(
        of: find.byKey(const Key('profile_heightCm')),
        matching: find.text('182.9'),
      ),
      findsOne,
    );
  });

  testWidgets('profile changes save as they are made, with no Save button', (
    tester,
  ) async {
    final fakes = await tester.pumpApp(user: user, scans: sampleTimeline);
    await openProfile(tester);
    expect(find.byKey(const Key('profile_submit')), findsNothing);

    await tester.tap(find.text('Female'));
    await tester.pumpAndSettle();
    expect(fakes.profiles.saved.last.sex, Sex.female);
    expect(find.text('Profile saved'), findsOne);

    await tester.enterText(find.byKey(const Key('profile_birthYear')), '1990');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(fakes.profiles.saved.last.birthYear, 1990);
    expect(fakes.profiles.saved.last.sex, Sex.female);

    await tester.enterText(find.byKey(const Key('profile_heightFeet')), '6');
    await tester.enterText(find.byKey(const Key('profile_heightInches')), '0');
    // Leaving the field saves too.
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
    expect(fakes.profiles.saved.last.heightCm, closeTo(182.9, 0.05));
  });

  testWidgets('an invalid birth year is shown, not saved', (tester) async {
    final fakes = await tester.pumpApp(user: user, scans: sampleTimeline);
    await openProfile(tester);
    final saves = fakes.profiles.saved.length;
    await tester.enterText(find.byKey(const Key('profile_birthYear')), '19');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(fakes.profiles.saved.length, saves);
    expect(find.textContaining('at least'), findsOne);
  });

  testWidgets('game mode turns on the level badge', (tester) async {
    await tester.pumpApp(user: user, scans: sampleTimeline);
    expect(find.byKey(const Key('home_level')), findsNothing);
    await openProfile(tester);
    await tester.ensureVisible(find.byKey(const Key('bodyStyle_gameMode')));
    await tester.tap(find.byKey(const Key('bodyStyle_gameMode')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('tab_body')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('home_level')), findsOne);
  });
}
