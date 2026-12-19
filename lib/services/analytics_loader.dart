import 'package:flutter/foundation.dart';

import '../data/analytics_repository.dart';
import '../models/analytics_input.dart';
import '../models/scores.dart';
import 'analytics_period.dart';
import 'analytics_service.dart';
import 'scoring_service.dart';

// Loads data from the database, then adds it up in the background with
// compute(), so the screen never freezes, even with many customers.
// (On the web, compute() simply runs it straight away.)

/// The whole Analytics report for a period.
Future<AnalyticsReport> loadAnalyticsReport(Period period) async {
  final AnalyticsInput input = await AnalyticsRepository.instance.load();
  return compute(buildReport, AnalyticsRequest(input, period));
}

/// Every customer's scores (trust, loyalty, segment, suggested limit).
Future<Map<int, CustomerScores>> loadScores() async {
  final AnalyticsInput input = await AnalyticsRepository.instance.load();
  return compute(scoreInput, input);
}

/// Just the trust scores, by customer id (for badges and sorting).
/// An empty map if they can't be worked out: scores are extra
/// information, so a problem here must not break the screen.
Future<Map<int, TrustScore>> loadTrustScores() async {
  try {
    final Map<int, CustomerScores> all = await loadScores();
    return {
      for (final MapEntry<int, CustomerScores> e in all.entries)
        e.key: e.value.trust,
    };
  } catch (error) {
    debugPrint('Could not work out trust scores: $error');
    return {};
  }
}
