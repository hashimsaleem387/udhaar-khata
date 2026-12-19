// The results of scoring one customer. Explainable on purpose: every
// score comes with the list of points that made it, so the screen can
// show WHY a customer got their score.

/// Trust tiers, from best to worst.
enum TrustTier {
  a,
  b,
  c,
  d,
  e;

  /// "A", "B"...
  String get letter => name.toUpperCase();

  /// What the tier means.
  String get label {
    switch (this) {
      case TrustTier.a:
        return 'Trusted';
      case TrustTier.b:
        return 'Good';
      case TrustTier.c:
        return 'Watch';
      case TrustTier.d:
        return 'Risky';
      case TrustTier.e:
        return 'Stop credit';
    }
  }

  /// D and E: give more udhaar carefully (or not at all).
  bool get isRisky => this == TrustTier.d || this == TrustTier.e;

  /// The tier for a score: A 80+, B 65–79, C 50–64, D 35–49, E below 35.
  static TrustTier of(int score) {
    if (score >= 80) return TrustTier.a;
    if (score >= 65) return TrustTier.b;
    if (score >= 50) return TrustTier.c;
    if (score >= 35) return TrustTier.d;
    return TrustTier.e;
  }
}

/// One line of a score's "why": e.g. "On-time repayment 80%: 24 / 30".
class ScoreFactor {
  final String label;

  /// Points given (a penalty has negative points).
  final int points;

  /// The most points this factor can give (0 for penalties).
  final int maxPoints;

  /// A short explanation in plain words, e.g. "8 of 10 paid on time".
  final String detail;

  const ScoreFactor({
    required this.label,
    required this.points,
    required this.maxPoints,
    required this.detail,
  });

  bool get isPenalty => points < 0;
}

/// Trust score (0–100): will they pay back on time?
class TrustScore {
  final int score;

  /// Null for new customers (not enough history yet).
  final TrustTier? tier;

  final List<ScoreFactor> factors;

  const TrustScore({required this.score, this.tier, this.factors = const []});

  /// Fewer than 3 udhaar entries: "New", a neutral 50.
  bool get isNew => tier == null;

  /// "A · Trusted", or "New".
  String get label => tier == null ? 'New' : '${tier!.letter} · ${tier!.label}';
}

/// Loyalty score (0–100): how valuable is the relationship? Separate
/// from trust: a loyal customer can still pay late.
class LoyaltyScore {
  final int score;
  final bool isNew;
  final List<ScoreFactor> factors;

  const LoyaltyScore({
    required this.score,
    this.isNew = false,
    this.factors = const [],
  });
}

/// Where a customer sits on loyalty × trust.
enum CustomerSegment {
  champions,
  watchClosely,
  occasionalGood,
  problem,
  newCustomer;

  String get label {
    switch (this) {
      case CustomerSegment.champions:
        return 'Champions';
      case CustomerSegment.watchClosely:
        return 'Watch closely';
      case CustomerSegment.occasionalGood:
        return 'Occasional good';
      case CustomerSegment.problem:
        return 'Problem';
      case CustomerSegment.newCustomer:
        return 'New';
    }
  }

  /// What to do with customers in this group.
  String get advice {
    switch (this) {
      case CustomerSegment.champions:
        return 'Reward them; a higher limit is safe';
      case CustomerSegment.watchClosely:
        return 'Keep the relationship, tighten the limit';
      case CustomerSegment.occasionalGood:
        return 'Pay well but come rarely';
      case CustomerSegment.problem:
        return 'Stop credit and collect';
      case CustomerSegment.newCustomer:
        return 'Not enough history yet';
    }
  }
}
