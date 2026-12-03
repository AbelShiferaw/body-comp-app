import 'package:app_body/app_body.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_body_renderer.dart';

class _Owner extends Notifier<String?> {
  @override
  String? build() => 'a';

  // A method, like the other controllers, so the test reads the same.
  // ignore: use_setters_to_change_properties
  void set(String? id) => state = id;
}

final _owner = NotifierProvider<_Owner, String?>(_Owner.new);

void main() {
  test('each account keeps its own game mode and style', () async {
    final stores = {
      'a': MemoryBodyStyleStore()
        ..gameMode = true
        ..saved = BodyStyle.midnight,
      'b': MemoryBodyStyleStore()..gameMode = false,
    };
    final container = ProviderContainer(
      overrides: [
        bodyPrefsOwnerProvider.overrideWith((ref) => ref.watch(_owner)),
        bodyStyleStoreProvider.overrideWith(
          (ref) => stores[ref.watch(bodyPrefsOwnerProvider)]!,
        ),
      ],
    );
    addTearDown(container.dispose);
    final subs = [
      container.listen(gameModeProvider, (_, _) {}),
      container.listen(bodyStyleSettingProvider, (_, _) {}),
    ];
    addTearDown(() {
      for (final s in subs) {
        s.close();
      }
    });
    await container.pump();
    await Future<void>.delayed(Duration.zero);
    expect(container.read(gameModeProvider), isTrue);
    expect(container.read(bodyStyleSettingProvider), BodyStyle.midnight);

    container.read(_owner.notifier).set('b');
    await container.pump();
    await Future<void>.delayed(Duration.zero);
    expect(container.read(gameModeProvider), isFalse);
    expect(container.read(bodyStyleSettingProvider), BodyStyle.defaultStyle);

    await container.read(gameModeProvider.notifier).set(on: true);
    expect(stores['b']!.gameMode, isTrue);
    expect(stores['a']!.gameMode, isTrue);
  });
}
