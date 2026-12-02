import 'package:material_ui/material_ui.dart';
import 'package:flutter_fixtures_core/flutter_fixtures_core.dart';

import 'host_scope.dart';

/// A dialog-based implementation of DataSelectorView
///
/// This adapter shows a Material dialog for users to select a fixture from
/// a collection. It is a plain class: the dialog widget itself is a private
/// implementation detail.
///
/// The dialog works in apps built on `package:material_ui` and in apps still
/// on `package:flutter/material.dart`. In the latter it cannot see the app's
/// theme, so it uses the default Material theme.
///
/// The [contextProvider] is called each time a dialog is shown, so the
/// adapter never holds on to a possibly-stale BuildContext:
///
/// ```dart
/// FixturesDialogView(
///   contextProvider: () => navigatorKey.currentContext!,
/// )
/// ```
class FixturesDialogView implements DataSelectorView {
  /// Supplies the BuildContext used to show the dialog, resolved per pick.
  final BuildContext Function() contextProvider;

  /// Creates a dialog view that resolves its context through [contextProvider].
  FixturesDialogView({required this.contextProvider});

  /// Creates a dialog view bound to a fixed [context].
  ///
  /// Prefer the default constructor with a provider when the view outlives
  /// the widget that created it (e.g. stored in an interceptor).
  FixturesDialogView.of(BuildContext context)
    : this(contextProvider: (() => context));

  @override
  Future<FixtureChoice?> pick(FixtureCollection fixture) {
    return showHostDialog<FixtureChoice>(
      context: contextProvider(),
      builder: (BuildContext context) => _FixtureDialog(fixture: fixture),
    );
  }
}

/// The dialog widget backing [FixturesDialogView].
class _FixtureDialog extends StatefulWidget {
  final FixtureCollection fixture;

  const _FixtureDialog({required this.fixture});

  @override
  State<_FixtureDialog> createState() => _FixtureDialogState();
}

class _FixtureDialogState extends State<_FixtureDialog> {
  late int _selectedIndex;
  bool _remember = false;

  final ScrollController _scrollController = ScrollController();

  @override
  void initState() {
    super.initState();
    final defaultIndex = widget.fixture.items.indexWhere(
      (e) => e.defaultOption == true,
    );
    _selectedIndex = defaultIndex >= 0 ? defaultIndex : 0;
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final items = widget.fixture.items;
    return AlertDialog(
      title: Text(widget.fixture.description),
      content: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.6,
        ),
        child: SizedBox(
          width: 300,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: RadioGroup<int>(
                  groupValue: _selectedIndex,
                  onChanged: (value) =>
                      setState(() => _selectedIndex = value ?? _selectedIndex),
                  child: Scrollbar(
                    thumbVisibility: true,
                    trackVisibility: true,
                    interactive: true,
                    controller: _scrollController,
                    child: ListView.builder(
                      controller: _scrollController,
                      shrinkWrap: true,
                      itemCount: items.length,
                      itemBuilder: (context, index) => RadioListTile<int>(
                        value: index,
                        title: Text(
                          '${items[index].identifier} - '
                          '${items[index].description}',
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              const Divider(height: 1),
              CheckboxListTile(
                value: _remember,
                onChanged: (value) =>
                    setState(() => _remember = value ?? false),
                title: const Text('Remember'),
                controlAffinity: ListTileControlAffinity.leading,
                contentPadding: EdgeInsets.zero,
                dense: true,
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(
            context,
            FixtureChoice(document: items[_selectedIndex], remember: _remember),
          ),
          child: const Text('Select'),
        ),
      ],
    );
  }
}
