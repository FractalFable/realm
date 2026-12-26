import 'package:flutter/widgets.dart';
import 'package:realm_core/realm_core.dart';

import '../focus_ring.dart';
import '../theme/realm_theme.dart';

/// The root of an app that looks like Realm. It follows the device from light
/// to dark, and shows people who use the keyboard where they are.
class RealmApp extends StatelessWidget {
  /// Creates an app with one page to start from.
  const RealmApp({
    required this.title,
    required Widget this.home,
    super.key,
    this.branding,
    this.brightness,
    this.locale,
    this.localizationsDelegates,
    this.supportedLocales = const [Locale('en')],
  }) : routerConfig = null,
       still = null;

  /// Creates an app whose pages have addresses.
  const RealmApp.router({
    required this.title,
    required RouterConfig<Object> this.routerConfig,
    super.key,
    this.branding,
    this.brightness,
    this.locale,
    this.localizationsDelegates,
    this.supportedLocales = const [Locale('en')],
  }) : home = null,
       still = null;

  /// Creates an app that only shows [still], such as while the real app is not
  /// known. It has no pages, so it leaves the address of the browser alone.
  const RealmApp.still({
    required Widget this.still,
    super.key,
    this.title = '',
    this.branding,
    this.brightness,
    this.locale,
    this.localizationsDelegates,
    this.supportedLocales = const [Locale('en')],
  }) : home = null,
       routerConfig = null;

  /// The name of the app, such as for the tab of the browser.
  final String title;

  /// The first page.
  final Widget? home;

  /// All that the app shows, without pages.
  final Widget? still;

  /// Finds the page for an address.
  final RouterConfig<Object>? routerConfig;

  /// Whose app this is, or `null` before that is known.
  final AppBranding? branding;

  /// Light or dark, or `null` to follow the device.
  final Brightness? brightness;

  /// The language, or `null` to follow the device.
  final Locale? locale;

  /// Load what the app says, such as from its ARB files.
  final Iterable<LocalizationsDelegate<Object?>>? localizationsDelegates;

  /// The languages that the app speaks.
  final List<Locale> supportedLocales;

  RealmStyle _style(BuildContext context) {
    final own = brightness ?? MediaQuery.platformBrightnessOf(context);
    return switch (branding) {
      final branding? => RealmStyle(branding, brightness: own),
      null => RealmStyle.neutral(brightness: own),
    };
  }

  Widget _frame(BuildContext context, Widget? child) {
    final style = _style(context);
    return RealmTheme(
      style: style,
      child: DefaultTextStyle(
        style: style.texts.body,
        child: IconTheme(
          data: IconThemeData(color: style.colors.ink, size: 24),
          child: DefaultSelectionStyle(
            cursorColor: style.colors.brand,
            selectionColor: style.colors.brand.withValues(alpha: 0.3),
            child: ColoredBox(
              color: style.colors.ground,
              child: FocusRing(child: child ?? const SizedBox.shrink()),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final color = _brandColor;
    return switch (routerConfig) {
      final routerConfig? => WidgetsApp.router(
        title: title,
        color: color,
        debugShowCheckedModeBanner: false,
        routerConfig: routerConfig,
        builder: _frame,
        locale: locale,
        localizationsDelegates: localizationsDelegates,
        supportedLocales: supportedLocales,
      ),
      null => WidgetsApp(
        title: title,
        color: color,
        debugShowCheckedModeBanner: false,
        pageRouteBuilder: home == null
            ? null
            : <T>(settings, builder) =>
                  RealmPageRoute<T>(settings: settings, builder: builder),
        home: home,
        builder: (context, child) => _frame(context, child ?? still),
        locale: locale,
        localizationsDelegates: localizationsDelegates,
        supportedLocales: supportedLocales,
      ),
    };
  }

  Color get _brandColor => switch (branding) {
    final branding? => RealmStyle(branding).colors.brand,
    null => RealmStyle.neutral().colors.brand,
  };
}

/// A page that comes out of the mist on top of the others.
class RealmPageRoute<T> extends PageRouteBuilder<T> {
  /// Creates a page.
  RealmPageRoute({required WidgetBuilder builder, super.settings})
    : super(
        transitionDuration: const Duration(milliseconds: 220),
        reverseTransitionDuration: const Duration(milliseconds: 160),
        pageBuilder: (context, _, _) => Semantics(
          scopesRoute: true,
          explicitChildNodes: true,
          child: builder(context),
        ),
        transitionsBuilder: (context, animation, _, child) {
          final rise = CurveTween(curve: Curves.easeOutCubic);
          return FadeTransition(
            opacity: animation.drive(rise),
            child: SlideTransition(
              position: animation.drive(
                Tween(
                  begin: MediaQuery.disableAnimationsOf(context)
                      ? Offset.zero
                      : const Offset(0, 0.02),
                  end: Offset.zero,
                ).chain(rise),
              ),
              child: child,
            ),
          );
        },
      );
}
