import 'dart:math';
import '../models/generated_pick.dart';
import '../models/lottery.dart';
import '../models/lottery_draw.dart';

class GeneratorService {
  static final GeneratorService _instance = GeneratorService._();
  GeneratorService._() : _rng = Random();
  GeneratorService.seeded(int seed) : _rng = Random(seed);
  static GeneratorService get instance => _instance;

  final Random _rng;

  static const _maxPatternAttempts = 60;

  /// True for main-number sets that many players pick by hand (birthdays,
  /// runs, sequences, single decade, all odd/even). Avoiding them does not
  /// change the odds of winning, only how many winners share a prize.
  static bool isPopularPattern(List<int> numbers, int poolMax) {
    if (numbers.length < 4) return false;
    final s = [...numbers]..sort();
    if (poolMax > 31 && s.last <= 31) return true;
    var run = 1;
    for (var i = 1; i < s.length; i++) {
      run = s[i] == s[i - 1] + 1 ? run + 1 : 1;
      if (run >= 3) return true;
    }
    final step = s[1] - s[0];
    var arithmetic = true;
    for (var i = 2; i < s.length; i++) {
      if (s[i] - s[i - 1] != step) arithmetic = false;
    }
    if (arithmetic) return true;
    if (s.every((n) => n ~/ 10 == s.first ~/ 10)) return true;
    if (s.every((n) => n.isOdd) || s.every((n) => n.isEven)) return true;
    return false;
  }

  static String _setKey(List<int> numbers) => ([...numbers]..sort()).join(',');

  GeneratedPick generate({
    required Lottery lottery,
    required PlayStyle style,
    required List<LotteryDraw> history,
    List<int> lockedMainNumbers = const [],
    List<int> lockedBonusNumbers = const [],
    Iterable<List<int>> avoidMainSets = const [],
  }) {
    // Sort newest-first so recency weights are applied correctly.
    final sorted = [...history]
      ..sort((a, b) => b.drawDate.compareTo(a.drawDate));

    // For shared pool lotteries, main generation must exclude locked bonus numbers
    final mainExclude = lottery.hasSeparateBonusPool
        ? <int>[]
        : lockedBonusNumbers;

    final avoid = {
      for (final d in history) _setKey(d.mainNumbers),
      for (final set in avoidMainSets) _setKey(set),
    };
    bool acceptable(List<int> m) =>
        !avoid.contains(_setKey(m)) &&
        !isPopularPattern(m, lottery.mainMax);

    var main = _generateMain(
      lottery,
      style,
      sorted,
      lockedNumbers: lockedMainNumbers,
      excludeNumbers: mainExclude,
    );
    for (var attempt = 1;
        attempt < _maxPatternAttempts && !acceptable(main);
        attempt++) {
      main = _generateMain(
        lottery,
        style,
        sorted,
        lockedNumbers: lockedMainNumbers,
        excludeNumbers: mainExclude,
      );
    }

    // Supplementary lotteries (Saturday Lotto, Oz Lotto, etc.) only have
    // supplementary numbers in historical draws for prize matching.
    // User-generated picks should NOT include supplementary numbers.
    final bonus = lottery.hasBonus && !lottery.bonusIsSupplementary
        ? _generateBonus(
            lottery,
            style,
            sorted,
            exclude: main,
            lockedNumbers: lockedBonusNumbers,
          )
        : null;

    // CRITICAL VALIDATION: For shared pool lotteries, ensure no duplicates
    if (!lottery.hasSeparateBonusPool && bonus != null) {
      final mainSet = main.toSet();
      final bonusSet = bonus.toSet();
      final duplicates = mainSet.intersection(bonusSet);

      assert(
        duplicates.isEmpty,
        'BUG: Duplicate numbers found in shared pool lottery ${lottery.id}: '
        'Main=$main, Bonus=$bonus, Duplicates=$duplicates',
      );

      if (duplicates.isNotEmpty) {
        throw StateError(
          'Generated duplicate numbers for shared pool lottery ${lottery.id}: '
          'numbers $duplicates appear in both main and bonus pools',
        );
      }
    }

    return GeneratedPick(
      lotteryId: lottery.id,
      style: style,
      mainNumbers: main,
      bonusNumbers: bonus,
      createdAt: DateTime.now(),
    );
  }

  // ── Main numbers ─────────────────────────────────────────────────────────

  List<int> _generateMain(
    Lottery lottery,
    PlayStyle style,
    List<LotteryDraw> history, {
    List<int> lockedNumbers = const [],
    List<int> excludeNumbers = const [],
  }) {
    // Validate locked numbers
    final validLocked = lockedNumbers
        .where((n) => n >= lottery.mainMin && n <= lottery.mainMax)
        .toSet()
        .toList()
      ..sort();

    // If we already have enough locked numbers, just return them
    if (validLocked.length >= lottery.mainCount) {
      return validLocked.take(lottery.mainCount).toList();
    }

    // Generate only the remaining numbers needed
    final remainingCount = lottery.mainCount - validLocked.length;
    final allMain = history.map((d) => d.mainNumbers).toList();

    // For shared pool: exclude both locked main AND locked bonus numbers
    final allExclude = [...validLocked, ...excludeNumbers];

    final generated = _generatePartial(
      lottery.mainMin,
      lottery.mainMax,
      remainingCount,
      style,
      allMain,
      exclude: allExclude,
    );

    // Combine locked and generated, then sort
    return [...validLocked, ...generated]..sort();
  }

  /// Generate partial numbers for a given style, excluding locked numbers.
  List<int> _generatePartial(
    int min,
    int max,
    int count,
    PlayStyle style,
    List<List<int>> history, {
    List<int> exclude = const [],
  }) {
    switch (style) {
      case PlayStyle.random:
        return _pickRandom(min, max, count, exclude: exclude);
      case PlayStyle.hot:
        return _pickByScore(min, max, count, history,
            favourHigh: true, exclude: exclude);
      case PlayStyle.cold:
        return _pickByScore(min, max, count, history,
            favourHigh: false, exclude: exclude);
      case PlayStyle.balanced:
        return _pickBalanced(min, max, count, exclude: exclude);
    }
  }

  // ── Bonus numbers ────────────────────────────────────────────────────────

  List<int> _generateBonus(
    Lottery lottery,
    PlayStyle style,
    List<LotteryDraw> history, {
    required List<int> exclude,
    List<int> lockedNumbers = const [],
  }) {
    final count = lottery.bonusCount!;
    final min = lottery.bonusMin!;
    final max = lottery.bonusMax!;

    // Validate locked bonus numbers
    final validLocked = lockedNumbers
        .where((n) => n >= min && n <= max)
        .toSet()
        .toList()
      ..sort();

    // If we already have enough locked bonus numbers, return them
    if (validLocked.length >= count) {
      return validLocked.take(count).toList();
    }

    final allBonus = history
        .where((d) => d.bonusNumbers != null)
        .map((d) => d.bonusNumbers!)
        .toList();
    final excludedNumbers = lottery.hasSeparateBonusPool
        ? validLocked
        : [...exclude, ...validLocked];
    final remainingCount = count - validLocked.length;

    final generated = _generatePartial(
      min,
      max,
      remainingCount,
      style,
      allBonus,
      exclude: excludedNumbers,
    );

    return [...validLocked, ...generated]..sort();
  }

  // ── Recency-weighted scoring ──────────────────────────────────────────────
  //
  // Draws are already sorted newest-first.
  // Window tiers:
  //   index  0–11  → 70% of total signal  ("recent trend")
  //   index 12–51  → 20%                  ("medium term")
  //   index 52+    → 10%                  ("background")
  //
  // Each draw within its tier contributes equally to that tier's share.

  Map<int, double> _scoreNumbers(
    int min,
    int max,
    List<List<int>> history, // newest-first
  ) {
    final scores = {for (var i = min; i <= max; i++) i: 0.0};
    if (history.isEmpty) return scores;

    final n1 = history.length.clamp(0, 12);
    final n2 = (history.length - 12).clamp(0, 40);
    final n3 = (history.length - 52).clamp(0, history.length);

    for (var i = 0; i < history.length; i++) {
      final double w;
      if (i < 12) {
        w = n1 > 0 ? 0.70 / n1 : 0.0;
      } else if (i < 52) {
        w = n2 > 0 ? 0.20 / n2 : 0.0;
      } else {
        w = n3 > 0 ? 0.10 / n3 : 0.0;
      }
      for (final n in history[i]) {
        if (scores.containsKey(n)) scores[n] = scores[n]! + w;
      }
    }
    return scores;
  }

  // ── Strategies ───────────────────────────────────────────────────────────

  List<int> _pickRandom(
    int min,
    int max,
    int count, {
    List<int> exclude = const [],
  }) {
    final pool = [for (var i = min; i <= max; i++) i]
      ..removeWhere(exclude.contains)
      ..shuffle(_rng);
    return (pool.take(count).toList()..sort());
  }

  /// Pick numbers biased by recency-weighted score.
  /// [favourHigh]=true → hot (high scores preferred);
  /// [favourHigh]=false → cold (low scores preferred).
  List<int> _pickByScore(
    int min,
    int max,
    int count,
    List<List<int>> history, {
    required bool favourHigh,
    List<int> exclude = const [],
  }) {
    if (history.isEmpty) return _pickRandom(min, max, count, exclude: exclude);
    final scores = _scoreNumbers(min, max, history);
    scores.removeWhere((k, _) => exclude.contains(k));

    // Sort: hot wants highest scores first, cold wants lowest
    final sorted = scores.entries.toList()
      ..sort(
        (a, b) => favourHigh
            ? b.value.compareTo(a.value)
            : a.value.compareTo(b.value),
      );

    // Build weighted pool: rank 1 gets weight = sorted.length, last gets 1.
    // This gives a soft bias — even rank-1 can lose to a lucky lower-rank pick.
    final pool = <int>[];
    for (var i = 0; i < sorted.length; i++) {
      final weight = sorted.length - i;
      for (var w = 0; w < weight; w++) {
        pool.add(sorted[i].key);
      }
    }
    pool.shuffle(_rng);

    final result = <int>[];
    for (final n in pool) {
      if (!result.contains(n)) {
        result.add(n);
        if (result.length == count) break;
      }
    }

    if (result.length < count) {
      result.addAll(
        _pickRandom(
          min,
          max,
          count - result.length,
          exclude: [...exclude, ...result],
        ),
      );
    }
    return result..sort();
  }

  List<int> _pickBalanced(
    int min,
    int max,
    int count, {
    List<int> exclude = const [],
  }) {
    final range = max - min + 1;
    final bucketSize = range / count;
    final result = <int>[];

    for (var i = 0; i < count; i++) {
      final bucketMin = min + (i * bucketSize).round();
      final bucketMax = (i == count - 1)
          ? max
          : min + ((i + 1) * bucketSize).round() - 1;
      final candidates = [
        for (var n = bucketMin; n <= bucketMax; n++)
          if (!result.contains(n) && !exclude.contains(n)) n,
      ];
      if (candidates.isEmpty) {
        result.addAll(_pickRandom(min, max, 1, exclude: [...result, ...exclude]));
      } else {
        result.add(candidates[_rng.nextInt(candidates.length)]);
      }
    }
    return result..sort();
  }
}
