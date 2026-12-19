/// All the shop's settings in one object.
///
/// They are saved in the `app_settings` table as "key -> text" rows.
/// A setting that was never saved uses the default written here.
/// Times of day are saved as minutes after midnight: 21:00 = 1260.
class AppSettings {
  final String shopName;
  final String shopPhone;

  /// Your Easypaisa/JazzCash number and account title, added to messages.
  final String paymentInfo;

  /// Days a customer gets to pay when nothing else is set.
  final int globalDefaultDueDays;

  /// Extra days after a due date or promise before it counts as late.
  final int graceDays;

  /// No reminders between these times (e.g. 21:00 to 09:00).
  final int quietHoursStartMinutes;
  final int quietHoursEndMinutes;

  final int maxRemindersPerCustomerPerWeek;

  // ---- Privacy ----
  final bool hideAmountsByDefault;
  final int autoHideSeconds;
  final bool requireAuthToReveal;
  final bool blockScreenshots;
  final bool appLockEnabled;

  /// When the daily "who to remind today" notification comes.
  final int dailyDigestMinutes;

  const AppSettings({
    this.shopName = 'Kohasar Mart',
    this.shopPhone = '',
    this.paymentInfo = '',
    this.globalDefaultDueDays = 7,
    this.graceDays = 1,
    this.quietHoursStartMinutes = 21 * 60,
    this.quietHoursEndMinutes = 9 * 60,
    this.maxRemindersPerCustomerPerWeek = 2,
    this.hideAmountsByDefault = true,
    this.autoHideSeconds = 10,
    this.requireAuthToReveal = false,
    this.blockScreenshots = false,
    this.appLockEnabled = false,
    this.dailyDigestMinutes = 10 * 60,
  });

  /// A copy with some settings changed; the rest stay the same.
  AppSettings copyWith({
    String? shopName,
    String? shopPhone,
    String? paymentInfo,
    int? globalDefaultDueDays,
    int? graceDays,
    int? quietHoursStartMinutes,
    int? quietHoursEndMinutes,
    int? maxRemindersPerCustomerPerWeek,
    bool? hideAmountsByDefault,
    int? autoHideSeconds,
    bool? requireAuthToReveal,
    bool? blockScreenshots,
    bool? appLockEnabled,
    int? dailyDigestMinutes,
  }) {
    return AppSettings(
      shopName: shopName ?? this.shopName,
      shopPhone: shopPhone ?? this.shopPhone,
      paymentInfo: paymentInfo ?? this.paymentInfo,
      globalDefaultDueDays: globalDefaultDueDays ?? this.globalDefaultDueDays,
      graceDays: graceDays ?? this.graceDays,
      quietHoursStartMinutes:
          quietHoursStartMinutes ?? this.quietHoursStartMinutes,
      quietHoursEndMinutes: quietHoursEndMinutes ?? this.quietHoursEndMinutes,
      maxRemindersPerCustomerPerWeek:
          maxRemindersPerCustomerPerWeek ?? this.maxRemindersPerCustomerPerWeek,
      hideAmountsByDefault: hideAmountsByDefault ?? this.hideAmountsByDefault,
      autoHideSeconds: autoHideSeconds ?? this.autoHideSeconds,
      requireAuthToReveal: requireAuthToReveal ?? this.requireAuthToReveal,
      blockScreenshots: blockScreenshots ?? this.blockScreenshots,
      appLockEnabled: appLockEnabled ?? this.appLockEnabled,
      dailyDigestMinutes: dailyDigestMinutes ?? this.dailyDigestMinutes,
    );
  }

  /// Every setting as "key -> text", ready to save.
  Map<String, String> toMap() {
    return {
      'shopName': shopName,
      'shopPhone': shopPhone,
      'paymentInfo': paymentInfo,
      'globalDefaultDueDays': '$globalDefaultDueDays',
      'graceDays': '$graceDays',
      'quietHoursStartMinutes': '$quietHoursStartMinutes',
      'quietHoursEndMinutes': '$quietHoursEndMinutes',
      'maxRemindersPerCustomerPerWeek': '$maxRemindersPerCustomerPerWeek',
      'hideAmountsByDefault': '$hideAmountsByDefault',
      'autoHideSeconds': '$autoHideSeconds',
      'requireAuthToReveal': '$requireAuthToReveal',
      'blockScreenshots': '$blockScreenshots',
      'appLockEnabled': '$appLockEnabled',
      'dailyDigestMinutes': '$dailyDigestMinutes',
    };
  }

  /// Builds the settings from saved rows. Anything missing or broken
  /// falls back to its default, so a bad value can never crash the app.
  factory AppSettings.fromMap(Map<String, String> saved) {
    const AppSettings d = AppSettings(); // the defaults

    int readInt(String key, int fallback) =>
        int.tryParse(saved[key] ?? '') ?? fallback;
    bool readBool(String key, bool fallback) {
      final String? value = saved[key];
      return value == null ? fallback : value == 'true';
    }

    return AppSettings(
      shopName: saved['shopName'] ?? d.shopName,
      shopPhone: saved['shopPhone'] ?? d.shopPhone,
      paymentInfo: saved['paymentInfo'] ?? d.paymentInfo,
      globalDefaultDueDays: readInt(
        'globalDefaultDueDays',
        d.globalDefaultDueDays,
      ),
      graceDays: readInt('graceDays', d.graceDays),
      quietHoursStartMinutes: readInt(
        'quietHoursStartMinutes',
        d.quietHoursStartMinutes,
      ),
      quietHoursEndMinutes: readInt(
        'quietHoursEndMinutes',
        d.quietHoursEndMinutes,
      ),
      maxRemindersPerCustomerPerWeek: readInt(
        'maxRemindersPerCustomerPerWeek',
        d.maxRemindersPerCustomerPerWeek,
      ),
      hideAmountsByDefault: readBool(
        'hideAmountsByDefault',
        d.hideAmountsByDefault,
      ),
      autoHideSeconds: readInt('autoHideSeconds', d.autoHideSeconds),
      requireAuthToReveal: readBool(
        'requireAuthToReveal',
        d.requireAuthToReveal,
      ),
      blockScreenshots: readBool('blockScreenshots', d.blockScreenshots),
      appLockEnabled: readBool('appLockEnabled', d.appLockEnabled),
      dailyDigestMinutes: readInt('dailyDigestMinutes', d.dailyDigestMinutes),
    );
  }
}
