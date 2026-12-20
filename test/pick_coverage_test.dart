import 'package:flutter_test/flutter_test.dart';
import 'package:lottfun_flutter/data/seed_lotteries.dart';
import 'package:lottfun_flutter/models/generated_pick.dart';
import 'package:lottfun_flutter/services/generator_service.dart';
import 'package:lottfun_flutter/services/pick_coverage.dart';

void main() {
  test('retries duplicate sets and keeps the widest coverage', () {
    final lottery = kSeedLotteries.firstWhere((l) => l.id == 'au_powerball');
    final attempts = [0, 0, 0];
    final picks = generateThreePicks(lottery, (i) {
      final offset = attempts[i]++ == 0 ? 0 : i * 7;
      return GeneratedPick(
        lotteryId: lottery.id,
        style: PlayStyle.random,
        mainNumbers: List.generate(7, (n) => n + 1 + offset),
        bonusNumbers: [1],
        createdAt: DateTime.now(),
      );
    });
    expect(picks.expand((p) => p.mainNumbers).toSet(), hasLength(21));
    expect(picks.expand((p) => p.bonusNumbers!).toSet(), hasLength(3));
  });

  for (final lottery in kSeedLotteries) {
    test('preserves ticket size and style for ${lottery.id}', () {
      const styles = [PlayStyle.balanced, PlayStyle.hot, PlayStyle.random];
      final picks = generateThreePicks(
        lottery,
        (i) => GeneratorService.instance.generate(
          lottery: lottery,
          style: styles[i],
          history: const [],
        ),
      );
      expect(picks.map((p) => p.style), styles);
      for (final p in picks) {
        expect(p.mainNumbers.toSet(), hasLength(lottery.mainCount));
        expect(
          p.bonusNumbers?.length ?? 0,
          lottery.bonusIsSupplementary ? 0 : lottery.bonusCount ?? 0,
        );
      }
    });
  }
}
