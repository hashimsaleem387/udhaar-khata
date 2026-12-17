import 'package:flutter/material.dart';

/// A search box with a magnifying-glass icon and an ✕ button to clear it.
///
/// `onChanged` is called on every letter typed (and with '' when cleared),
/// so the list below can update while you type.
class SearchField extends StatefulWidget {
  final String hintText;
  final ValueChanged<String> onChanged;

  const SearchField({
    super.key,
    required this.hintText,
    required this.onChanged,
  });

  @override
  State<SearchField> createState() => _SearchFieldState();
}

class _SearchFieldState extends State<SearchField> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  /// Empties the box, tells the screen, and hides the keyboard.
  void _clear() {
    _controller.clear();
    widget.onChanged('');
    FocusScope.of(context).unfocus();
    setState(() {}); // redraw so the ✕ button disappears
  }

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: _controller,
      decoration: InputDecoration(
        hintText: widget.hintText,
        prefixIcon: const Icon(Icons.search),
        // Only show ✕ when there is something to clear.
        suffixIcon: _controller.text.isEmpty
            ? null
            : IconButton(
                icon: const Icon(Icons.clear),
                tooltip: 'Clear search',
                onPressed: _clear,
              ),
      ),
      textCapitalization: TextCapitalization.words,
      textInputAction: TextInputAction.search,
      onChanged: (text) {
        widget.onChanged(text);
        setState(() {}); // redraw so the ✕ button appears/disappears
      },
    );
  }
}
