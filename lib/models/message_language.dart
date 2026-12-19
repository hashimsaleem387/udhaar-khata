/// The language a customer's reminder messages are written in.
enum MessageLanguage {
  english,
  urdu,
  romanUrdu;

  /// The words shown on screen.
  String get label {
    switch (this) {
      case MessageLanguage.english:
        return 'English';
      case MessageLanguage.urdu:
        return 'Urdu (اردو)';
      case MessageLanguage.romanUrdu:
        return 'Roman Urdu';
    }
  }
}
