import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart'
    show DefaultCupertinoLocalizations;
import 'package:material_ui/material_ui.dart';

/// Gives this package's widgets the Material ancestors they need when the
/// host app does not provide them.
///
/// `package:material_ui` and the Material library bundled with the Flutter
/// SDK (`package:flutter/material.dart`) are separate libraries with separate
/// `Theme`, `MaterialLocalizations` and `ScaffoldMessenger` types, so an app
/// built on the bundled one offers nothing a `material_ui` widget can find.
/// In that case this supplies English localizations and a default theme
/// following the platform brightness. In an app built on `material_ui` it is
/// a pass-through and the app's own theme and localizations apply.
class HostScope extends StatelessWidget {
  final Widget child;

  const HostScope({super.key, required this.child});

  /// The host's `material_ui` localizations, or null when it has none.
  static MaterialLocalizations? materialLocalizationsOf(BuildContext context) =>
      Localizations.of<MaterialLocalizations>(context, MaterialLocalizations);

  /// Whether `material_ui` is there both where a route is opened from and
  /// under [navigator], where the route is built. The stock helpers read
  /// localizations at both, and the two can differ: the recorder toolbar
  /// carries its own [HostScope], and apps can be nested.
  static bool spans(BuildContext context, NavigatorState navigator) =>
      materialLocalizationsOf(context) != null &&
      materialLocalizationsOf(navigator.context) != null;

  @override
  Widget build(BuildContext context) {
    if (materialLocalizationsOf(context) != null) return child;
    // The English fallback must not flip a right-to-left app's layout.
    final direction = Directionality.maybeOf(context) ?? TextDirection.ltr;
    return Localizations(
      // The bundled delegates only support English.
      locale: const Locale('en', 'US'),
      delegates: const [
        DefaultMaterialLocalizations.delegate,
        DefaultCupertinoLocalizations.delegate,
        DefaultWidgetsLocalizations.delegate,
      ],
      child: Directionality(
        textDirection: direction,
        child: Theme(
          data: ThemeData(
            brightness:
                MediaQuery.maybePlatformBrightnessOf(context) ??
                Brightness.light,
          ),
          child: child,
        ),
      ),
    );
  }
}

/// [showDialog] for any host app.
///
/// In a `material_ui` app this is plain [showDialog]. Otherwise the dialog is
/// wrapped in a [HostScope], and nothing is looked up from the host that only
/// a `material_ui` app has.
Future<T?> showHostDialog<T>({
  required BuildContext context,
  required WidgetBuilder builder,
}) {
  final navigator = Navigator.of(context, rootNavigator: true);
  if (HostScope.spans(context, navigator)) {
    return showDialog<T>(context: context, builder: builder);
  }
  return navigator.push<T>(
    DialogRoute<T>(
      context: context,
      themes: InheritedTheme.capture(from: context, to: navigator.context),
      barrierLabel: 'Dismiss',
      traversalEdgeBehavior: TraversalEdgeBehavior.closedLoop,
      builder: (context) => HostScope(child: Builder(builder: builder)),
    ),
  );
}

/// [showModalBottomSheet] for any host app; see [showHostDialog].
Future<T?> showHostBottomSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
}) {
  final navigator = Navigator.of(context);
  if (HostScope.spans(context, navigator)) {
    return showModalBottomSheet<T>(
      context: context,
      showDragHandle: true,
      builder: builder,
    );
  }
  return navigator.push<T>(
    _HostBottomSheetRoute<T>(
      builder: builder,
      capturedThemes: InheritedTheme.capture(
        from: context,
        to: navigator.context,
      ),
      isScrollControlled: false,
      showDragHandle: true,
      barrierLabel: 'Scrim',
    ),
  );
}

/// The sheet itself reads localizations above its builder, so the scope has
/// to wrap the whole page.
class _HostBottomSheetRoute<T> extends ModalBottomSheetRoute<T> {
  _HostBottomSheetRoute({
    required super.builder,
    required super.isScrollControlled,
    super.capturedThemes,
    super.showDragHandle,
    super.barrierLabel,
  });

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) {
    return HostScope(
      child: Builder(
        builder: (context) =>
            super.buildPage(context, animation, secondaryAnimation),
      ),
    );
  }
}

/// Shows [message] briefly at the bottom of the screen.
///
/// A snackbar when the host app is built on `material_ui`. Otherwise there is
/// no `ScaffoldMessenger` this package can reach, and the message is drawn in
/// the app's overlay instead.
void showHostNotice(BuildContext context, String message) {
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (messenger != null) {
    messenger.showSnackBar(SnackBar(content: Text(message)));
    return;
  }
  final overlay = Overlay.maybeOf(context, rootOverlay: true);
  if (overlay == null) return;
  late final OverlayEntry entry;
  entry = OverlayEntry(
    builder: (context) => HostScope(child: _Notice(message: message)),
  );
  overlay.insert(entry);
  Timer(const Duration(seconds: 4), () {
    entry.remove();
    entry.dispose();
  });
}

class _Notice extends StatelessWidget {
  final String message;

  const _Notice({required this.message});

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return SafeArea(
      // Announced by screen readers, like the snackbar it stands in for.
      child: Semantics(
        liveRegion: true,
        container: true,
        child: Align(
          alignment: Alignment.bottomCenter,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Material(
              color: colors.inverseSurface,
              elevation: 6,
              borderRadius: BorderRadius.circular(4),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 14,
                ),
                child: Text(
                  message,
                  style: TextStyle(color: colors.onInverseSurface),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
