import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_menu/tavern_menu.dart';
import 'package:tavern_venue/tavern_venue.dart';

/// Root Flutter web shell for Tavern guests ordering from a table QR link.
class TavernGuestApp extends StatefulWidget {
  /// Creates a [TavernGuestApp] configured from runtime [bootstrap].
  const TavernGuestApp({
    required this.bootstrap,
    required this.venueRepository,
    required this.menuRepository,
    super.key,
    this.themeMode = .system,
  });

  /// Runtime venue branding and capability flags.
  final VenueBootstrap bootstrap;

  /// Where the opening hours come from.
  final VenueRepository venueRepository;

  /// Where the menu comes from.
  final MenuRepository menuRepository;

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
    final branding = widget.bootstrap.branding;

    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: branding.name,
      theme: buildRealmTheme(branding),
      darkTheme: buildRealmTheme(branding, brightness: .dark),
      themeMode: widget.themeMode,
      home: Scaffold(
        key: const ValueKey('tavern_guest_scaffold'),
        appBar: AppBar(
          title: VenueTitle(branding: branding),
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
        body: MultiBlocProvider(
          providers: [
            BlocProvider(
              create: (_) {
                final cubit = OpeningHoursCubit(widget.venueRepository);
                unawaited(cubit.load());
                return cubit;
              },
            ),
            BlocProvider(
              create: (_) {
                final cubit = MenuCubit(widget.menuRepository);
                unawaited(cubit.load());
                return cubit;
              },
            ),
          ],
          child: Column(
            children: [
              OpeningHoursButton(languageCode: _language.name),
              Expanded(child: MenuScreen(language: _language)),
            ],
          ),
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
