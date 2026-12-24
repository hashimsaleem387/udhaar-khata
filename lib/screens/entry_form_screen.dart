import 'package:flutter/material.dart';

import '../core/utils/safe_log.dart';
import 'package:flutter/services.dart';

import '../core/utils/rupee_input.dart';
import '../core/theme/app_colors.dart';
import '../core/theme/app_spacing.dart';
import '../core/theme/app_text_styles.dart';
import '../core/utils/date_format.dart';
import '../core/utils/money_format.dart';
import '../data/ledger_repository.dart';
import '../models/customer.dart';
import '../models/entry_item.dart';
import '../models/ledger_entry.dart';
import '../models/promise_draft.dart';
import '../services/privacy_controller.dart';
import '../widgets/entry_helpers.dart';
import '../widgets/item_rows_editor.dart';
import '../widgets/promise_picker.dart';
import '../widgets/reason_dialog.dart';
import '../widgets/reminder_permissions.dart';
import '../widgets/saved_check.dart';
import '../core/utils/save_problem.dart';

/// How the udhaar amount is entered.
enum EntryMode {
  /// One amount box: "Rs 1,200".
  total,

  /// A list of items with prices; the amount is their total.
  items,
}

/// Form to record one "Udhaar given" or "Payment received", or to
/// change one that was saved before.
///
/// The same screen is used for both types: `type` decides the title,
/// the colour and what gets saved. Pass `entry` to edit it: saving then
/// asks for a reason, which goes in the activity log.
/// When it closes it sends back `true` if something was saved.
///
/// Udhaar can be typed two ways (the "Total | Items" switch at the top):
/// just the total, or item by item ("Ghee 2kg  Rs 1,000").
class EntryFormScreen extends StatefulWidget {
  /// Whose khata this entry goes into.
  final Customer customer;

  /// Udhaar given or payment received.
  final EntryType type;

  /// The entry to edit, or null to add a new one.
  final LedgerEntry? entry;

  /// An amount to start with, e.g. the promised amount when you tap
  /// "Mark paid" on a reminder notification.
  final int? initialAmountPaisa;

  const EntryFormScreen({
    super.key,
    required this.customer,
    required this.type,
    this.entry,
    this.initialAmountPaisa,
  });

  @override
  State<EntryFormScreen> createState() => _EntryFormScreenState();
}

class _EntryFormScreenState extends State<EntryFormScreen> {
  final _formKey = GlobalKey<FormState>();
  final _amountController = TextEditingController();
  final _noteController = TextEditingController();
  late final ItemRowsController _items;

  /// Item texts typed before, for the suggestions. Empty until loaded.
  List<String> _pastItems = const [];

  /// Total or Items. Editing an itemized entry starts on Items.
  EntryMode _mode = EntryMode.total;

  /// The chosen day. Starts as today (or the entry's day when editing).
  DateTime _date = today();

  /// Short helper: are we editing (true) or adding (false)?
  bool get _isEditing => widget.entry != null;

  /// Only udhaar can be itemized (a payment is just an amount).
  bool get _canItemize => widget.type == EntryType.creditGiven;

  /// "Customer kab dega?": only for NEW udhaar.
  late PromiseDraft _promise;
  bool get _canPromise => widget.type == EntryType.creditGiven && !_isEditing;

  @override
  void initState() {
    super.initState();
    // "Remind customer" starts on when there is a phone to send to.
    _promise = PromiseDraft(remindCustomer: widget.customer.phone != null);
    final int? start = widget.initialAmountPaisa;
    if (start != null && start > 0) {
      _amountController.text = (start ~/ paisaPerRupee).toString();
    }
    final LedgerEntry? old = widget.entry;
    if (old != null) {
      // Start with the saved values. The box shows whole rupees.
      _amountController.text = (old.amountPaisa ~/ paisaPerRupee).toString();
      _noteController.text = old.note ?? '';
      _date = dateOnly(old.createdAt);
    }
    _items = ItemRowsController(items: old?.items ?? const []);
    if (old != null && old.isItemized && _canItemize) _mode = EntryMode.items;
    // The total at the bottom follows the item prices.
    _items.addListener(_redraw);
    _amountController.addListener(_redraw);
    if (_canItemize) _loadPastItems();
    // The "saved · Undo" bar of the entry before would lie over Save.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) ScaffoldMessenger.of(context).clearSnackBars();
    });
  }

  void _redraw() {
    if (mounted) setState(() {});
  }

  Future<void> _loadPastItems() async {
    try {
      final List<String> past = await LedgerRepository.instance.pastItemTexts();
      if (mounted) setState(() => _pastItems = past);
    } catch (error, stack) {
      // Suggestions are extra: the form works without them.
      logError('Could not load past items', error, stack);
    }
  }

  /// True while saving, so the button can't be pressed twice.
  bool _saving = false;

  /// Red for udhaar given, green for payment received.
  Color get _color =>
      widget.type == EntryType.creditGiven ? AppColors.gave : AppColors.got;

  @override
  void dispose() {
    _amountController.dispose();
    _noteController.dispose();
    _items.dispose();
    super.dispose();
  }

  /// The amount that will be saved, in paisa (0 if nothing typed yet).
  int get _amountPaisa => _mode == EntryMode.items
      ? _items.totalPaisa
      : rupeesToPaisa(int.tryParse(_amountController.text.trim()) ?? 0);

  /// Switches between Total and Items, carrying over what makes sense:
  /// the items' total becomes the amount when going back to Total.
  void _setMode(EntryMode mode) {
    if (mode == _mode) return;
    FocusScope.of(context).unfocus();
    setState(() {
      if (mode == EntryMode.total && _items.totalPaisa > 0) {
        _amountController.text = (_items.totalPaisa ~/ paisaPerRupee)
            .toString();
      }
      _mode = mode;
    });
    if (mode == EntryMode.items) {
      // Put the cursor in the first empty item box.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        for (final ItemRowData row in _items.rows) {
          if (row.text.text.trim().isEmpty) {
            row.textFocus.requestFocus();
            return;
          }
        }
      });
    }
  }

  /// Error message for the amount field, or null when it is OK.
  String? _validateAmount(String? value) {
    if (value == null || value.trim().isEmpty) {
      return 'Please enter an amount';
    }
    final String? paisa = rupeeProblem(value);
    if (paisa != null) return paisa;
    final int? amount = int.tryParse(value.trim());
    if (amount == null || amount <= 0) {
      return 'Amount must be more than 0';
    }
    return null;
  }

  /// Opens the calendar. Future dates can't be picked.
  Future<void> _pickDate() async {
    final DateTime? picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2000),
      lastDate: today(),
    );
    // `picked` is null if the user pressed Cancel.
    if (picked != null) setState(() => _date = picked);
  }

  /// The exact time to save: now if the day is today; otherwise midday
  /// of the chosen day (we don't know the real time of an old entry).
  DateTime get _createdAt {
    // Editing and the day did not change: keep the exact old time.
    final LedgerEntry? old = widget.entry;
    if (old != null && dateOnly(old.createdAt) == _date) return old.createdAt;
    if (_date == today()) return DateTime.now();
    return DateTime(_date.year, _date.month, _date.day, 12);
  }

  void _showMessage(String text) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _save() async {
    if (_saving) return;
    if (!_formKey.currentState!.validate()) return;

    final bool itemized = _mode == EntryMode.items;
    final List<EntryItem> items = itemized ? _items.items : const [];
    if (itemized && items.isEmpty) {
      _showMessage('Add at least one item with its price');
      return;
    }
    if (itemized && _amountPaisa > rupeesToPaisa(999999999)) {
      _showMessage('The total is too big');
      return;
    }
    // Items: the amount is their total. Total: the box (whole rupees;
    // the database keeps paisa).
    final int amountPaisa = itemized
        ? EntryItem.totalOf(items)
        : rupeesToPaisa(int.parse(_amountController.text.trim()));
    final String note = _noteController.text.trim();

    // Block the button NOW, before anything is waited for: otherwise a
    // fast double tap saves the entry twice.
    setState(() => _saving = true);
    bool saved = false;
    try {
      saved = await _askAndSave(amountPaisa, items, note);
    } catch (error, stack) {
      logError('Could not save entry', error, stack);
      if (mounted) _showMessage(saveProblem(error));
    } finally {
      // Not saved (cancelled, or a problem): everything typed is still
      // here, and Save works again.
      if (!saved && mounted) setState(() => _saving = false);
    }
  }

  /// The questions, then saving. False = the person cancelled.
  Future<bool> _askAndSave(
    int amountPaisa,
    List<EntryItem> items,
    String note,
  ) async {
    // New udhaar for a risky customer: warn first (never block).
    if (_canPromise &&
        !await confirmCreditWarning(context, widget.customer, amountPaisa)) {
      return false;
    }
    if (!mounted) return false;
    // A promise with reminders: make sure notifications can show.
    if (_canPromise && _promise.wantsReminders) {
      await ensureReminderPermissions(context);
      if (!mounted) return false;
    }

    // Editing: ask why first. Cancel = don't save.
    String? reason;
    if (_isEditing) {
      reason = await showReasonDialog(
        context,
        title: 'Save changes?',
        message: 'Why are you changing this entry?',
        confirmText: 'Save',
        required: true,
      );
      if (reason == null) return false;
    }

    final LedgerEntry? old = widget.entry;
    // The new entry (with its id), for Undo. Stays null when editing.
    LedgerEntry? added;
    if (old == null) {
      final LedgerEntry entry = LedgerEntry(
        customerId: widget.customer.id!,
        type: widget.type,
        amountPaisa: amountPaisa,
        createdAt: _createdAt,
        // An empty note is saved as "no note" (null).
        note: note.isEmpty ? null : note,
        items: items,
      );
      final int id = await LedgerRepository.instance.addEntry(
        entry,
        // The promise is for the amount given now.
        promise: _canPromise && _promise.hasPromise
            ? _promise.toPromise(
                customerId: widget.customer.id!,
                amountPaisa: amountPaisa,
                now: DateTime.now(),
              )
            : null,
      );
      added = entry.withId(id);
    } else {
      final bool dayChanged = dateOnly(old.createdAt) != _date;
      await LedgerRepository.instance.editEntry(
        old.copyWith(
          // Same rupees as before? Keep the exact old amount.
          amountPaisa:
              old.amountPaisa ~/ paisaPerRupee == amountPaisa ~/ paisaPerRupee
              ? old.amountPaisa
              : amountPaisa,
          createdAt: _createdAt,
          note: () => note.isEmpty ? null : note,
          // Switched to Total = the old item list is dropped.
          items: items,
          // A new day = work out the due date again.
          dueDate: dayChanged ? () => null : null,
        ),
        reason: reason!,
      );
    }
    // A small buzz: saved.
    HapticFeedback.mediumImpact();
    if (old == null) {
      await sendReceiptIfWanted(
        widget.customer,
        widget.type,
        amountPaisa,
        items: items,
      );
    }
    if (!mounted) return true;
    // A big tick, in the entry's colour.
    showSavedCheck(context, color: _color);
    // Undo for a new entry. (Not when a promise was made with it:
    // undo would leave the promise behind.)
    final LedgerEntry? undoable = _canPromise && _promise.hasPromise
        ? null
        : added;
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          _isEditing
              ? 'Entry updated'
              : '${widget.type.label}'
                    '${PrivacyController.instance.moneyIfShown(amountPaisa, ": ")} saved',
        ),
        // Closes by itself after a few seconds (with Undo it would
        // otherwise stay until tapped).
        persist: false,
        action: undoable == null
            ? null
            : SnackBarAction(
                label: 'Undo',
                onPressed: () async {
                  try {
                    await LedgerRepository.instance.deleteEntry(
                      undoable,
                      reason: 'Undo after saving',
                    );
                  } catch (error, stack) {
                    logError('Could not undo', error, stack);
                    messenger.showSnackBar(
                      const SnackBar(
                        content: Text(
                          'Could not undo. Delete it in the khata.',
                        ),
                      ),
                    );
                  }
                },
              ),
      ),
    );
    Navigator.pop(context, true);
    return true;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(
          _isEditing
              ? 'Edit ${widget.type.label.toLowerCase()}'
              : widget.type.label,
        ),
        // The app bar takes the type's colour, so it's obvious which
        // kind of entry you are adding.
        backgroundColor: _color,
        // Dark text on the lighter dark-mode red/green, white in light mode.
        foregroundColor: AppColors.onMoney,
        iconTheme: IconThemeData(color: AppColors.onMoney),
        actionsIconTheme: IconThemeData(color: AppColors.onMoney),
        titleTextStyle: Theme.of(
          context,
        ).appBarTheme.titleTextStyle?.copyWith(color: AppColors.onMoney),
      ),
      body: Form(
        key: _formKey,
        // The Save bar is part of the body (not bottomNavigationBar), so
        // it rides up above the keyboard and is always reachable.
        child: Column(
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.all(AppSpacing.md),
                children: [
                  Text(widget.customer.name, style: AppTextStyles.heading),
                  const SizedBox(height: AppSpacing.md),
                  if (_canItemize) ...[
                    SegmentedButton<EntryMode>(
                      segments: const [
                        ButtonSegment(
                          value: EntryMode.total,
                          label: Text('Total'),
                          icon: Icon(Icons.payments_outlined),
                        ),
                        ButtonSegment(
                          value: EntryMode.items,
                          label: Text('Items'),
                          icon: Icon(Icons.list_alt),
                        ),
                      ],
                      selected: {_mode},
                      showSelectedIcon: false,
                      onSelectionChanged: (s) => _setMode(s.first),
                    ),
                    const SizedBox(height: AppSpacing.md),
                  ],
                  if (_mode == EntryMode.total)
                    _amountField()
                  else
                    ItemRowsEditor(controller: _items, pastItems: _pastItems),
                  const SizedBox(height: AppSpacing.md),

                  // Date: tap to open the calendar.
                  OutlinedButton.icon(
                    onPressed: _pickDate,
                    icon: const Icon(Icons.calendar_today),
                    label: Text('Date: ${formatDate(_date)}'),
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size.fromHeight(56),
                      alignment: Alignment.centerLeft,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.md),

                  // Optional note.
                  TextFormField(
                    controller: _noteController,
                    decoration: InputDecoration(
                      labelText: 'Note (optional)',
                      hintText: _mode == EntryMode.items
                          ? 'e.g. Sent with his son'
                          : 'e.g. Atta 10kg, sugar',
                    ),
                    textCapitalization: TextCapitalization.sentences,
                    maxLength: 100,
                  ),
                  const SizedBox(height: AppSpacing.md),

                  if (_canPromise)
                    PromisePicker(
                      value: _promise,
                      customerHasPhone: widget.customer.phone != null,
                      onChanged: (draft) => setState(() => _promise = draft),
                    ),
                ],
              ),
            ),
            _saveBar(),
          ],
        ),
      ),
    );
  }

  Widget _amountField() {
    return TextFormField(
      controller: _amountController,
      decoration: const InputDecoration(
        labelText: 'Amount *',
        prefixText: 'Rs ',
      ),
      keyboardType: TextInputType.number,
      // Blocks anything that isn't a digit (no dots, no minus),
      // and at most 9 digits (up to Rs 999,999,999).
      inputFormatters: [const RupeeInputFormatter()],
      autofocus: !_isEditing,
      style: AppTextStyles.amountLarge.copyWith(color: _color),
      validator: _validateAmount,
    );
  }

  /// "Total: Rs 1,650   [ Save ]", always at the bottom.
  Widget _saveBar() {
    final int itemCount = _items.items.length;
    return Material(
      elevation: 8,
      color: Theme.of(context).colorScheme.surface,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.md,
            AppSpacing.sm,
            AppSpacing.md,
            AppSpacing.sm,
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _mode == EntryMode.items
                          ? 'Total · $itemCount ${itemCount == 1 ? 'item' : 'items'}'
                          : 'Total',
                      style: AppTextStyles.small,
                    ),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(
                        formatMoney(_amountPaisa),
                        style: AppTextStyles.amount.copyWith(color: _color),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              ElevatedButton(
                onPressed: _saving ? null : _save,
                style: ElevatedButton.styleFrom(
                  backgroundColor: _color,
                  foregroundColor: AppColors.onMoney,
                  minimumSize: const Size(140, 52),
                ),
                child: Text(_isEditing ? 'Save changes' : 'Save'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
