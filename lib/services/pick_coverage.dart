import '../models/generated_pick.dart';
import '../models/lottery.dart';

/// Prefer fresh main numbers within each style, with bounded work even
/// when the pool is small or a strategy always returns the same numbers.
List<GeneratedPick> generateThreePicks(
  Lottery lottery,
  GeneratedPick Function(int index) generate,
) {
  final picks = <GeneratedPick>[];
  final used = <int>{};
  for (var index = 0; index < 3; index++) {
    GeneratedPick? best;
    var bestScore = -1;
    for (var attempt = 0; attempt < 16; attempt++) {
      final candidate = generate(index);
      final numbers = candidate.mainNumbers.toSet();
      final repeated = picks.any((p) => numbers.containsAll(p.mainNumbers));
      final score = repeated ? 0 : 1 + numbers.difference(used).length;
      if (score > bestScore) {
        best = candidate;
        bestScore = score;
      }
      if (score == lottery.mainCount + 1) break;
    }
    picks.add(best!);
    used.addAll(best.mainNumbers);
  }

  if (lottery.bonusCount != 1 || lottery.bonusIsSupplementary) return picks;
  final pool = [for (var n = lottery.bonusMin!; n <= lottery.bonusMax!; n++) n]
    ..shuffle();
  final bonuses = <int>{};
  return picks.map((pick) {
    final bonus = pick.bonusNumbers!.single;
    if (bonuses.add(bonus)) return pick;
    final replacement = pool.firstWhere(
      (n) =>
          !bonuses.contains(n) &&
          (lottery.hasSeparateBonusPool || !pick.mainNumbers.contains(n)),
      orElse: () => bonus,
    );
    bonuses.add(replacement);
    return GeneratedPick(
      lotteryId: pick.lotteryId,
      style: pick.style,
      mainNumbers: pick.mainNumbers,
      bonusNumbers: [replacement],
      createdAt: pick.createdAt,
    );
  }).toList();
}
