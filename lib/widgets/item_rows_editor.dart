import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/utils/rupee_input.dart';
import '../core/theme/app_colors.dart';
import '../core/theme/app_spacing.dart';
import '../core/theme/app_text_styles.dart';
import '../core/utils/money_format.dart';
import '../models/entry_item.dart';
import '../services/item_suggestions.dart';

// The "Items" side of the udhaar form: one row per thing bought.
//
//   [ Ghee 2kg            ] [ Rs 1,000 ]
//   [ Sugar 5kg           ] [ Rs   650 ]
//   + Add item
//
// Each row is ONE free-text box (the quantity is part of the text, the
// way it is said in the shop) and a price. No +/- buttons. Swipe a row
// left to remove it (with Undo).

/// One row being typed. It owns its text boxes, so they keep what was
/// typed while rows are added and removed around them.
class ItemRowData {
  /// Never changes, so Flutter knows which row is which after a swipe.
  final int id;
  final TextEditingController text;
  final TextEditingController price;
  final FocusNode textFocus = FocusNode();
  final FocusNode priceFocus = FocusNode();

  ItemRowData(this.id, {String text = '', int? pricePaisa})
    : text = TextEditingController(text: text),
      price = TextEditingController(
        text: pricePaisa == null
            ? ''
            : (pricePaisa ~/ paisaPerRupee).toString(),
      );

  /// The price typed, in paisa (0 when the box is empty).
  int get pricePaisa => rupeesToPaisa(int.tryParse(price.text.trim()) ?? 0);

  /// Nothing typed in either box: this row is ignored when saving.
  bool get isBlank => text.text.trim().isEmpty && price.text.trim().isEmpty;

  void dispose() {
    text.dispose();
    price.dispose();
    textFocus.dispose();
    priceFocus.dispose();
  }
}

/// Keeps the list of rows and tells the screen when the total changes.
class ItemRowsController extends ChangeNotifier {
  final List<ItemRowData> rows = [];

  /// Rows taken out by a swipe. They are kept (not disposed) until the
  /// screen closes, so Undo can put them back.
  final List<ItemRowData> _removed = [];
  int _nextId = 0;

  ItemRowsController({List<EntryItem> items = const []}) {
    for (final EntryItem item in items) {
      _add(
        ItemRowData(_nextId++, text: item.text, pricePaisa: item.pricePaisa),
      );
    }
    if (rows.isEmpty) _add(ItemRowData(_nextId++));
  }

  void _add(ItemRowData row) {
    // Any typing changes the total, so the screen redraws it.
    row.text.addListener(notifyListeners);
    row.price.addListener(notifyListeners);
    rows.add(row);
  }

  /// Adds an empty row at the bottom and returns it.
  ItemRowData addRow() {
    final ItemRowData row = ItemRowData(_nextId++);
    _add(row);
    notifyListeners();
    return row;
  }

  /// Takes a row out. Returns where it was, for Undo.
  int remove(ItemRowData row) {
    final int index = rows.indexOf(row);
    rows.removeAt(index);
    _removed.add(row);
    // Always keep one row to type in.
    if (rows.isEmpty) _add(ItemRowData(_nextId++));
    notifyListeners();
    return index;
  }

  /// Puts a removed row back where it was.
  void undoRemove(ItemRowData row, int index) {
    _removed.remove(row);
    // The empty row added in its place is no longer needed.
    if (rows.length == 1 && rows.single.isBlank) {
      _removed.add(rows.removeAt(0));
    }
    rows.insert(index.clamp(0, rows.length), row);
    notifyListeners();
  }

  /// All prices added up, in paisa.
  int get totalPaisa => rows.fold(0, (sum, r) => sum + r.pricePaisa);

  /// The rows that have something typed, as items to save.
  List<EntryItem> get items => [
    for (final ItemRowData r in rows)
      if (!r.isBlank)
        EntryItem(text: r.text.text.trim(), pricePaisa: r.pricePaisa),
  ];

  @override
  void dispose() {
    for (final ItemRowData r in [...rows, ..._removed]) {
      r.dispose();
    }
    super.dispose();
  }
}

/// The rows, the "+ Add item" button, and the autocomplete.
class ItemRowsEditor extends StatelessWidget {
  final ItemRowsController controller;

  /// Item texts used before, most used first (for suggestions).
  final List<String> pastItems;

  const ItemRowsEditor({
    super.key,
    required this.controller,
    required this.pastItems,
  });

  void _addAndFocus() {
    final ItemRowData row = controller.addRow();
    // The new box exists after the next frame; then put the cursor in it.
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => row.textFocus.requestFocus(),
    );
  }

  void _removeWithUndo(BuildContext context, ItemRowData row) {
    final String name = row.text.text.trim();
    final int index = controller.remove(row);
    HapticFeedback.lightImpact();
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        content: Text(name.isEmpty ? 'Item removed' : '"$name" removed'),
        // Closes by itself after a few seconds (with Undo it would
        // otherwise stay until tapped).
        persist: false,
        action: SnackBarAction(
          label: 'Undo',
          onPressed: () => controller.undoRemove(row, index),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (int i = 0; i < controller.rows.length; i++)
            _ItemRow(
              key: ValueKey(controller.rows[i].id),
              row: controller.rows[i],
              number: i + 1,
              pastItems: pastItems,
              isLast: i == controller.rows.length - 1,
              onRemove: () => _removeWithUndo(context, controller.rows[i]),
              onNextRow: _addAndFocus,
            ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: _addAndFocus,
              icon: const Icon(Icons.add),
              label: const Text('Add item'),
              style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
            ),
          ),
          if (controller.rows.length > 1)
            Text(
              'To remove an item, tap its cross or swipe the row left',
              style: AppTextStyles.small,
            ),
        ],
      ),
    );
  }
}

class _ItemRow extends StatelessWidget {
  final ItemRowData row;
  final int number;
  final List<String> pastItems;
  final bool isLast;
  final VoidCallback onRemove;
  final VoidCallback onNextRow;

  const _ItemRow({
    super.key,
    required this.row,
    required this.number,
    required this.pastItems,
    required this.isLast,
    required this.onRemove,
    required this.onNextRow,
  });

  /// Error for a row: blank rows are fine (skipped), a half-filled row
  /// is not.
  String? _checkText(String? value) {
    if (row.isBlank) return null;
    return (value ?? '').trim().isEmpty ? 'What is it?' : null;
  }

  String? _checkPrice(String? value) {
    if (row.isBlank) return null;
    if (rupeeProblem(value) != null) return 'No paisa';
    final int? rupees = int.tryParse((value ?? '').trim());
    return rupees == null || rupees <= 0 ? 'Price?' : null;
  }

  @override
  Widget build(BuildContext context) {
    return Dismissible(
      key: ValueKey('dismiss-${row.id}'),
      direction: DismissDirection.endToStart,
      onDismissed: (_) => onRemove(),
      background: Container(
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: AppSpacing.md),
        margin: const EdgeInsets.only(bottom: AppSpacing.sm),
        decoration: BoxDecoration(
          color: AppColors.gave,
          borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
        ),
        child: const Icon(Icons.delete_outline, color: Colors.white),
      ),
      child: Padding(
        padding: const EdgeInsets.only(bottom: AppSpacing.sm),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              flex: 3,
              child: RawAutocomplete<String>(
                textEditingController: row.text,
                focusNode: row.textFocus,
                optionsBuilder: (value) =>
                    matchItemTexts(pastItems, value.text),
                // Picking a suggestion jumps to the price.
                onSelected: (_) => row.priceFocus.requestFocus(),
                fieldViewBuilder: (context, controller, focus, onSubmit) =>
                    TextFormField(
                      controller: controller,
                      focusNode: focus,
                      decoration: InputDecoration(
                        labelText: 'Item $number',
                        hintText: 'e.g. Ghee 2kg',
                      ),
                      textCapitalization: TextCapitalization.sentences,
                      textInputAction: TextInputAction.next,
                      inputFormatters: [LengthLimitingTextInputFormatter(40)],
                      validator: _checkText,
                      onFieldSubmitted: (_) => row.priceFocus.requestFocus(),
                    ),
                optionsViewBuilder: (context, onSelected, options) =>
                    _Suggestions(options: options, onSelected: onSelected),
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              flex: 2,
              child: TextFormField(
                controller: row.price,
                focusNode: row.priceFocus,
                decoration: const InputDecoration(
                  labelText: 'Price',
                  prefixText: 'Rs ',
                ),
                keyboardType: TextInputType.number,
                // Whole rupees only, up to Rs 9,999,999 per item.
                inputFormatters: [const RupeeInputFormatter(maxDigits: 7)],
                textInputAction: TextInputAction.next,
                validator: _checkPrice,
                // "Next" on the last price starts a new row, so a long
                // list can be typed without touching the screen.
                onFieldSubmitted: (_) {
                  if (isLast && !row.isBlank) {
                    onNextRow();
                  } else {
                    FocusScope.of(context).nextFocus();
                  }
                },
              ),
            ),
            // A clear way to remove a row. (Text boxes catch sideways
            // drags for the cursor, so a swipe that starts on the text
            // may not remove the row; this button always works.)
            SizedBox(
              width: 48,
              height: 56,
              child: IconButton(
                tooltip: 'Remove item',
                padding: EdgeInsets.zero,
                icon: const Icon(Icons.close, size: 20),
                color: AppColors.textSecondary,
                onPressed: onRemove,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The list of suggestions under an item box.
class _Suggestions extends StatelessWidget {
  final Iterable<String> options;
  final AutocompleteOnSelected<String> onSelected;

  const _Suggestions({required this.options, required this.onSelected});

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.topLeft,
      child: Material(
        elevation: 4,
        borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 240, maxWidth: 320),
          child: ListView(
            padding: EdgeInsets.zero,
            shrinkWrap: true,
            children: [
              for (final String option in options)
                ListTile(
                  dense: true,
                  leading: const Icon(Icons.history, size: 20),
                  title: Text(option, overflow: TextOverflow.ellipsis),
                  onTap: () => onSelected(option),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
