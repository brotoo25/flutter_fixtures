import 'package:material_ui/material_ui.dart';

/// Gives this package's widgets the Material ancestors they need when the
/// host app does not provide them.
///
/// `package:material_ui` and the Material library bundled with the Flutter
/// SDK (`package:flutter/material.dart`) are separate libraries with separate
/// `Theme` and `MaterialLocalizations` types, so an app built on the bundled
/// one offers nothing a `material_ui` widget can find. In that case this
/// supplies English localizations and a default theme following the platform
/// brightness. In an app built on `material_ui` it is a pass-through and the
/// app's own theme and localizations apply.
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
