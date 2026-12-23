/// Light or dark look.
enum ThemeChoice {
  /// Follow the phone (dark at night if the phone does that).
  phone,
  light,
  dark;

  String get label {
    switch (this) {
      case ThemeChoice.phone:
        return 'Same as phone';
      case ThemeChoice.light:
        return 'Light';
      case ThemeChoice.dark:
        return 'Dark';
    }
  }
}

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

  /// When the daily "who to remind today" notification comes. Automatic
  /// reminders are also queued for this time.
  final int dailyDigestMinutes;

  // ---- Automatic reminder rules (Reminders Center) ----

  /// Master switch: false = the app plans no automatic reminders.
  final bool autoRemindersEnabled;

  /// Remind this many days BEFORE the due date (0 = don't).
  final int remindBeforeDueDays;

  /// Remind ON the due date.
  final bool remindOnDueDate;

  /// When overdue, remind again every this many days.
  final int overdueRepeatDays;

  /// After every new entry, open WhatsApp/SMS with a short receipt
  /// ("Rs 1,200 udhaar add hua · New balance Rs 5,600").
  final bool shareReceiptAfterEntry;

  /// Analytics: a customer who owes money and hasn't had an entry for
  /// this many days is "disappearing" (the biggest loss risk).
  final int disappearingAfterDays;

  /// Remind me to make a backup when the last one is this many days old.
  /// 0 = never remind.
  final int backupReminderDays;

  /// When a backup file was last made (null = never).
  final DateTime? lastBackupAt;

  /// Light, dark, or the same as the phone.
  final ThemeChoice theme;

  const AppSettings({
    this.shopName = 'My shop',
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
    this.autoRemindersEnabled = true,
    this.remindBeforeDueDays = 1,
    this.remindOnDueDate = true,
    this.overdueRepeatDays = 3,
    this.shareReceiptAfterEntry = false,
    this.disappearingAfterDays = 15,
    this.backupReminderDays = 7,
    this.lastBackupAt,
    this.theme = ThemeChoice.phone,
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
    bool? autoRemindersEnabled,
    int? remindBeforeDueDays,
    bool? remindOnDueDate,
    int? overdueRepeatDays,
    bool? shareReceiptAfterEntry,
    int? disappearingAfterDays,
    int? backupReminderDays,
    DateTime? Function()? lastBackupAt,
    ThemeChoice? theme,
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
      autoRemindersEnabled: autoRemindersEnabled ?? this.autoRemindersEnabled,
      remindBeforeDueDays: remindBeforeDueDays ?? this.remindBeforeDueDays,
      remindOnDueDate: remindOnDueDate ?? this.remindOnDueDate,
      overdueRepeatDays: overdueRepeatDays ?? this.overdueRepeatDays,
      shareReceiptAfterEntry:
          shareReceiptAfterEntry ?? this.shareReceiptAfterEntry,
      disappearingAfterDays:
          disappearingAfterDays ?? this.disappearingAfterDays,
      backupReminderDays: backupReminderDays ?? this.backupReminderDays,
      lastBackupAt: lastBackupAt == null ? this.lastBackupAt : lastBackupAt(),
      theme: theme ?? this.theme,
    );
  }

  /// The saved names of the settings that belong to the phone, not to a
  /// khata (the same ones as in [withPhoneSettingsOf]).
  static const Set<String> phoneKeys = {
    'theme',
    'hideAmountsByDefault',
    'autoHideSeconds',
    'requireAuthToReveal',
    'blockScreenshots',
    'appLockEnabled',
  };

  /// These settings, with the look, lock and hidden amounts of [other].
  /// Those belong to the phone, so they stay when another shop opens.
  AppSettings withPhoneSettingsOf(AppSettings other) => copyWith(
    theme: other.theme,
    hideAmountsByDefault: other.hideAmountsByDefault,
    autoHideSeconds: other.autoHideSeconds,
    requireAuthToReveal: other.requireAuthToReveal,
    blockScreenshots: other.blockScreenshots,
    appLockEnabled: other.appLockEnabled,
  );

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
      'autoRemindersEnabled': '$autoRemindersEnabled',
      'remindBeforeDueDays': '$remindBeforeDueDays',
      'remindOnDueDate': '$remindOnDueDate',
      'overdueRepeatDays': '$overdueRepeatDays',
      'shareReceiptAfterEntry': '$shareReceiptAfterEntry',
      'disappearingAfterDays': '$disappearingAfterDays',
      'backupReminderDays': '$backupReminderDays',
      // Empty text = never.
      'lastBackupAt': lastBackupAt?.toIso8601String() ?? '',
      'theme': theme.name,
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
      autoRemindersEnabled: readBool(
        'autoRemindersEnabled',
        d.autoRemindersEnabled,
      ),
      remindBeforeDueDays: readInt(
        'remindBeforeDueDays',
        d.remindBeforeDueDays,
      ),
      remindOnDueDate: readBool('remindOnDueDate', d.remindOnDueDate),
      overdueRepeatDays: readInt('overdueRepeatDays', d.overdueRepeatDays),
      shareReceiptAfterEntry: readBool(
        'shareReceiptAfterEntry',
        d.shareReceiptAfterEntry,
      ),
      disappearingAfterDays: readInt(
        'disappearingAfterDays',
        d.disappearingAfterDays,
      ),
      backupReminderDays: readInt('backupReminderDays', d.backupReminderDays),
      lastBackupAt: DateTime.tryParse(saved['lastBackupAt'] ?? ''),
      theme: ThemeChoice.values.asNameMap()[saved['theme']] ?? d.theme,
    );
  }
}
