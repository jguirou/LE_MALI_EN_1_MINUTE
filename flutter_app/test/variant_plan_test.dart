import 'package:flutter_test/flutter_test.dart';
import 'package:explorons_mali/engine/variant_plan.dart';

void main() {
  test(
    'All ten plans stay inside the source and previews use their output timeline',
    () {
      expect(videoVariants.length, 10);
      for (final duration in [1.0, 6.0, 60.0, 300.0]) {
        for (final variant in videoVariants) {
          final plan = planVariant(variant.id, duration);
          expect(plan.segments, isNotEmpty, reason: variant.id);
          for (final s in [...plan.segments, ...plan.preview()]) {
            expect(s.start, greaterThanOrEqualTo(0));
            expect(s.end, lessThanOrEqualTo(duration + .00001));
            expect(s.end, greaterThanOrEqualTo(s.start));
            expect(s.frames, greaterThan(0));
            expect(s.speed, inInclusiveRange(.5, 2));
          }
          final preview = plan.preview();
          expect(
            preview.fold(0, (n, s) => n + s.frames),
            (plan.duration * 30).round() < 240
                ? (plan.duration * 30).round()
                : 240,
            reason: '${variant.id}: exact excerpt frame count',
          );
        }
      }
    },
  );
  test(
    'Speed, replay, freeze and condensed edits produce genuinely different timelines',
    () {
      expect(planVariant('dynamic', 60).duration, lessThan(60));
      expect(planVariant('slow', 60).duration, greaterThan(60));
      expect(planVariant('cuts', 60).duration, lessThan(60));
      expect(planVariant('flashback', 60).duration, greaterThan(60));
      expect(planVariant('freeze', 60).duration, closeTo(61, .04));
      expect(planVariant('short', 300).duration, closeTo(30, .04));
      expect(planVariant('zoom', 60).duration, closeTo(60, .04));
      final plan = planVariant('slow', 120);
      expect(plan.previewStart, greaterThan(0));
      expect(plan.preview().any((s) => s.speed == .5), true);
      expect(plan.preview().first.start, greaterThan(0));
      expect(planVariant('freeze', 60).preview().any((s) => s.freeze), true);
      expect(() => planVariant('dynamic', .2), throwsStateError);
    },
  );
}
