import 'package:flutter_test/flutter_test.dart';
import 'package:lottfun_flutter/data/seed_lotteries.dart';
import 'package:lottfun_flutter/models/generated_pick.dart';
import 'package:lottfun_flutter/models/lottery_draw.dart';
import 'package:lottfun_flutter/services/generator_service.dart';

void main() {
  group('isPopularPattern', () {
    bool popular(List<int> n, [int max = 45]) =>
        GeneratorService.isPopularPattern(n, max);

    test('flags birthday-only sets when pool exceeds 31', () {
      expect(popular([2, 7, 14, 19, 25, 30]), isTrue);
      expect(popular([2, 7, 14, 19, 25, 30], 31), isFalse);
    });

    test('flags runs, sequences, single decade and all odd/even', () {
      expect(popular([4, 12, 13, 14, 33, 41]), isTrue);
      expect(popular([5, 10, 15, 20, 25, 30, 35], 47), isTrue);
      expect(popular([40, 41, 43, 45, 47], 50), isTrue);
      expect(popular([3, 9, 17, 23, 35, 41]), isTrue);
      expect(popular([2, 8, 16, 24, 36, 44]), isTrue);
    });

    test('accepts an ordinary spread', () {
      expect(popular([3, 12, 18, 27, 34, 42]), isFalse);
    });
  });

  for (final lottery in kSeedLotteries) {
    test('${lottery.id} never returns popular patterns', () {
      final gen = GeneratorService.seeded(lottery.id.hashCode);
      for (final style in PlayStyle.values) {
        for (var i = 0; i < 100; i++) {
          final pick =
              gen.generate(lottery: lottery, style: style, history: const []);
          expect(
            GeneratorService.isPopularPattern(
                pick.mainNumbers, lottery.mainMax),
            isFalse,
            reason: '$style produced ${pick.mainNumbers}',
          );
        }
      }
    });
  }

  test('avoids saved picks and past draws', () {
    final lottery = kSeedLotteries.firstWhere((l) => l.id == 'au_powerball');
    final first = GeneratorService.seeded(7)
        .generate(lottery: lottery, style: PlayStyle.random, history: const [])
        .mainNumbers;

    final avoidingSaved = GeneratorService.seeded(7).generate(
      lottery: lottery,
      style: PlayStyle.random,
      history: const [],
      avoidMainSets: [first],
    );
    expect(avoidingSaved.mainNumbers, isNot(equals(first)));

    final avoidingDraw = GeneratorService.seeded(7).generate(
      lottery: lottery,
      style: PlayStyle.random,
      history: [
        LotteryDraw(
          lotteryId: lottery.id,
          drawDate: DateTime(2026, 1, 1),
          mainNumbers: first,
        ),
      ],
    );
    expect(avoidingDraw.mainNumbers, isNot(equals(first)));
  });

  test('hot leans towards frequent numbers without collapsing to one set', () {
    final lottery = kSeedLotteries.firstWhere((l) => l.id == 'au_ozlotto');
    const hotSet = {3, 11, 19, 27, 35, 42, 46};
    final history = List.generate(
      20,
      (i) => LotteryDraw(
        lotteryId: lottery.id,
        drawDate: DateTime(2026, 1, 1).subtract(Duration(days: 7 * i)),
        mainNumbers: hotSet.toList(),
      ),
    );
    final gen = GeneratorService.seeded(42);
    var hits = 0;
    final distinct = <String>{};
    const runs = 200;
    for (var i = 0; i < runs; i++) {
      final pick =
          gen.generate(lottery: lottery, style: PlayStyle.hot, history: history);
      hits += pick.mainNumbers.where(hotSet.contains).length;
      distinct.add(pick.mainNumbers.join(','));
    }
    expect(hits / runs, greaterThan(1.5));
    expect(distinct.length, greaterThan(runs * 0.9));
  });
}
