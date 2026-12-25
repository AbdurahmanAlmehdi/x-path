import 'package:test/test.dart';
import 'package:xp_engine/xp_engine.dart';

void main() {
  group('StepPlan', () {
    test('is made from a step and its input', () {
      final plan = StepPlan.of(
        const CommandStep(),
        const CommandInput(ProcessCommand('ls'), sideEffect: true),
      );

      expect(plan.kind, 'command');
      expect(plan.input['executable'], 'ls');
      expect(plan.sideEffect, isTrue);
    });
  });

  group('StepRegistry', () {
    test('finds a step by kind', () {
      const command = CommandStep();
      final registry = StepRegistry([command]);

      expect(registry['command'], same(command));
      expect(registry['nope'], isNull);
      expect(registry.kinds, ['command']);
    });

    test('rejects two steps of the same kind', () {
      expect(
        () => StepRegistry([const CommandStep(), const CommandStep()]),
        throwsA(isA<ArgumentError>()),
      );
    });
  });
}
