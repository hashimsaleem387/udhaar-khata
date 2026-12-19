/// How a reminder reaches the customer.
///
/// Both open an app on the phone with the message already typed in;
/// the shopkeeper presses Send. Nothing is sent without you.
enum ReminderChannel {
  whatsapp,
  sms;

  /// The words shown on screen.
  String get label => this == ReminderChannel.whatsapp ? 'WhatsApp' : 'SMS';
}
