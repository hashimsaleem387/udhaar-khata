import 'package:flutter/widgets.dart';

import 'data_changes.dart';

/// Reloads a screen when something in the khata changes, but only while
/// it can be SEEN. A screen behind another one (or a tab that is not
/// open) just remembers that it is old, and reloads when it shows again.
/// So saving one entry no longer makes every tab read the whole khata.
///
/// Many changes in a row cause at most one extra reload.
mixin ReloadOnChange<T extends StatefulWidget> on State<T> {
  bool _visible = true;
  bool _old = false;
  Future<void>? _running;

  /// Reads the data again and redraws.
  Future<void> reload();

  @override
  void initState() {
    super.initState();
    DataChanges.instance.addListener(_changed);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Flutter switches tickers off for everything that is not on screen.
    _visible = TickerMode.valuesOf(context).enabled;
    if (_visible && _old) _changed();
  }

  @override
  void dispose() {
    DataChanges.instance.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (!mounted) return;
    _old = true;
    if (!_visible || _running != null) return;
    _old = false;
    _running = reload().whenComplete(() {
      _running = null;
      if (_old) _changed();
    });
  }
}
