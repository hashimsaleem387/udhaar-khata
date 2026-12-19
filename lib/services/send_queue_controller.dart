import 'package:flutter/foundation.dart';

import '../data/reminder_repository.dart';
import '../models/reminder.dart';
import '../models/reminder_channel.dart';
import '../models/reminder_item.dart';
import 'reminder_delivery.dart' as delivery;

/// Opens WhatsApp/SMS for one reminder. True if it opened.
typedef QueueOpener = Future<bool> Function(ReminderItem item);

/// Saves what happened to one reminder.
typedef QueueRecorder = Future<void> Function(Reminder reminder);

/// "Send queue" mode: sends a list of reminders one person at a time.
///
/// 1. `openCurrent()` opens WhatsApp (or SMS) for the current person with
///    the message ready.
/// 2. You press Send there and come back to the app. The screen notices
///    (app resumed) and calls `onReturned()`: the person is marked as
///    sent and the queue moves to the next one.
/// 3. `skip()` moves on without sending. Leaving the screen pauses: the
///    people not done yet stay "to send" and can be resumed later.
class SendQueueController extends ChangeNotifier {
  SendQueueController(
    List<ReminderItem> items, {
    this.alreadySent = 0,
    int? total,
    QueueOpener? open,
    QueueRecorder? markSent,
    QueueRecorder? markSkipped,
    QueueRecorder? markFailed,
  }) : _items = List.unmodifiable(items),
       total = total ?? alreadySent + items.length,
       _open = open ?? _defaultOpen,
       _markSent = markSent ?? _defaultSent,
       _markSkipped = markSkipped ?? ReminderRepository.instance.markSkipped,
       _markFailed = markFailed ?? ReminderRepository.instance.markFailed;

  final List<ReminderItem> _items;

  /// Sent before this queue started (when a paused bulk run resumes).
  final int alreadySent;

  /// Everyone in the run, for "7 / 23 sent".
  final int total;

  final QueueOpener _open;
  final QueueRecorder _markSent;
  final QueueRecorder _markSkipped;
  final QueueRecorder _markFailed;

  int _index = 0;
  int _sent = 0;
  int _skipped = 0;
  int _failed = 0;
  bool _waiting = false;
  bool _busy = false;

  static Future<bool> _defaultOpen(ReminderItem item) =>
      delivery.openReminder(item.reminder, item.customer);

  static Future<void> _defaultSent(Reminder reminder) =>
      ReminderRepository.instance.markSent(reminder, reminder.channel);

  /// The person whose turn it is, or null when everyone is done.
  ReminderItem? get current => _index < _items.length ? _items[_index] : null;

  /// The next person (shown as "Next: ..."), or null.
  ReminderItem? get next =>
      _index + 1 < _items.length ? _items[_index + 1] : null;

  bool get isFinished => _index >= _items.length;

  /// True after WhatsApp/SMS was opened, until you come back.
  bool get waitingForReturn => _waiting;

  int get sentCount => alreadySent + _sent;
  int get skippedCount => _skipped;
  int get failedCount => _failed;

  /// 0.0 to 1.0, for the progress bar.
  double get progress =>
      total == 0 ? 1 : (alreadySent + _index).clamp(0, total) / total;

  /// "7 / 23 sent".
  String get progressLabel => '$sentCount / $total sent';

  /// The channel of the current person ("WhatsApp" or "SMS").
  ReminderChannel? get currentChannel => current?.reminder.channel;

  /// Opens WhatsApp/SMS for the current person.
  Future<void> openCurrent() async {
    final ReminderItem? item = current;
    if (item == null || _busy) return;
    _busy = true;
    try {
      if (await _open(item)) {
        _waiting = true;
      } else {
        // Bad number or the app is missing: note it and move on.
        await _markFailed(item.reminder);
        _failed++;
        _index++;
      }
    } finally {
      _busy = false;
      notifyListeners();
    }
  }

  /// You came back from WhatsApp/SMS: the current person counts as sent.
  Future<void> onReturned() async {
    final ReminderItem? item = current;
    if (!_waiting || item == null || _busy) return;
    _busy = true;
    _waiting = false;
    try {
      await _markSent(item.reminder);
      _sent++;
      _index++;
    } finally {
      _busy = false;
      notifyListeners();
    }
  }

  /// Moves on without sending to the current person.
  Future<void> skip() async {
    final ReminderItem? item = current;
    if (item == null || _busy) return;
    _busy = true;
    _waiting = false;
    try {
      await _markSkipped(item.reminder);
      _skipped++;
      _index++;
    } finally {
      _busy = false;
      notifyListeners();
    }
  }
}
