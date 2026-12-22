import 'package:chess_coach/controller.dart';
import 'package:chess_coach/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';

void main() {
  testWidgets('phone board supports play, engine reply and coaching', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final controller = GameController(engine: FakeEngine(), store: MemoryStore());
    await tester.pumpWidget(ChessCoachApp(controller: controller));
    await tester.pumpAndSettle();
    expect(find.text('Your turn · White'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('square-e2')));
    await tester.tap(find.byKey(const ValueKey('square-e4')));
    await tester.pumpAndSettle();
    expect(controller.game.moves, ['e2e4', 'e7e5']);
    await tester.tap(find.text('What’s my plan?'));
    await tester.pumpAndSettle();
    expect(controller.plans.length, 2);
    expect(find.text('Highlighted on board'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('board remains usable with larger text on a small phone', (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    tester.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final controller = GameController(engine: FakeEngine(), store: MemoryStore());
    await tester.pumpWidget(ChessCoachApp(controller: controller));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('square-a1')), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
