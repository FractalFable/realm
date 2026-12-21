import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_menu/tavern_menu.dart';

/// Root Flutter web shell for Tavern guests ordering from a table QR link.
class TavernGuestApp extends StatefulWidget {
  /// Creates a [TavernGuestApp] configured from runtime [bootstrap].
  const TavernGuestApp({
    required this.menuRepository,
    super.key,
    this.bootstrap,
    this.themeMode = .system,
  });

  /// Where the menu comes from.
  final MenuRepository menuRepository;

  /// Runtime venue branding and capability flags; defaults to `Example Venue`.
  final VenueBootstrap? bootstrap;

  /// Theme brightness mode used by [MaterialApp].
  final ThemeMode themeMode;

  @override
  State<TavernGuestApp> createState() => _TavernGuestAppState();
}

class _TavernGuestAppState extends State<TavernGuestApp> {
  late MenuLanguage _language = MenuLanguage.fromCode(
    WidgetsBinding.instance.platformDispatcher.locale.languageCode,
  );

  @override
  Widget build(BuildContext context) {
    final branding =
        widget.bootstrap?.branding ??
        VenueBranding(name: 'Example Venue', primaryColorArgb: 0xFF6B2D5C);

    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: branding.name,
      theme: buildRealmTheme(branding),
      darkTheme: buildRealmTheme(branding, brightness: .dark),
      themeMode: widget.themeMode,
      home: Scaffold(
        key: const ValueKey('tavern_guest_scaffold'),
        appBar: AppBar(
          title: Text(branding.name),
          actions: [
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: _LanguageButton(
                language: _language,
                onChanged: (language) => setState(() => _language = language),
              ),
            ),
          ],
        ),
        body: BlocProvider(
          create: (_) {
            final cubit = MenuCubit(widget.menuRepository);
            unawaited(cubit.load());
            return cubit;
          },
          child: MenuScreen(language: _language),
        ),
      ),
    );
  }
}

/// Switches to the other language, named in that language.
class _LanguageButton extends StatelessWidget {
  const _LanguageButton({required this.language, required this.onChanged});

  final MenuLanguage language;
  final ValueChanged<MenuLanguage> onChanged;

  @override
  Widget build(BuildContext context) {
    final (other, label) = switch (language) {
      .en => (MenuLanguage.sl, 'Slovenščina'),
      .sl => (MenuLanguage.en, 'English'),
    };
    return Semantics(
      identifier: 'tavern_guest_language_button',
      child: TextButton(
        key: const ValueKey('tavern_guest_language_button'),
        onPressed: () => onChanged(other),
        child: Text(label),
      ),
    );
  }
}
