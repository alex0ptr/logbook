import 'dart:async';

import 'package:flutter_test/flutter_test.dart';

/// Tests run with "reduce motion" on, so that the endless player animation
/// does not keep `pumpAndSettle` from settling. Tests of the animation turn
/// it off again.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  setUp(() {
    final binding = TestWidgetsFlutterBinding.ensureInitialized();
    binding.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
  });
  tearDown(() {
    TestWidgetsFlutterBinding.instance.platformDispatcher
        .clearAccessibilityFeaturesTestValue();
  });
  await testMain();
}
