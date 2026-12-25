import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../cubit/songs_cubit.dart';
import 'songs_strings.dart';

/// Where guests ask for a song, and see what became of those that their table
/// wanted. Needs a [SongsCubit] above it.
class SongsPage extends StatefulWidget {
  /// Creates the page in the language [languageCode].
  const SongsPage({required this.languageCode, super.key});

  /// Language of the texts, such as `sl`.
  final String languageCode;

  @override
  State<SongsPage> createState() => _SongsPageState();
}

class _SongsPageState extends State<SongsPage> {
  late final SongsCubit _cubit = context.read();
  final _title = TextEditingController();
  final _artist = TextEditingController();
  late final _code = TextEditingController(text: _cubit.venueCode);
  bool _hasTried = false;
  bool _isSent = false;

  @override
  void dispose() {
    _title.dispose();
    _artist.dispose();
    _code.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    setState(() {
      _hasTried = true;
      _isSent = false;
    });
    // It does nothing while something is missing, and the page says what.
    final isSent = await _cubit.ask(title: _title.text, artist: _artist.text);
    if (isSent && mounted) {
      setState(() {
        _hasTried = false;
        _isSent = true;
        _title.clear();
        _artist.clear();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = SongsStrings.fromCode(widget.languageCode);
    final state = context.watch<SongsCubit>().state;
    return Scaffold(
      appBar: AppBar(
        leading: Semantics(
          identifier: 'tavern_songs_back_button',
          child: IconButton(
            key: const ValueKey('tavern_songs_back_button'),
            tooltip: strings.back,
            icon: const Icon(Icons.arrow_back),
            onPressed: () => Navigator.pop(context),
          ),
        ),
        title: Text(strings.open),
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: switch (state) {
            SongsLoading() => const SizedBox.shrink(),
            SongsNoTable() => Padding(
              padding: const EdgeInsets.all(16),
              child: Text(strings.tableGone, textAlign: .center),
            ),
            final SongsReady ready => _form(ready, strings),
          },
        ),
      ),
    );
  }

  Widget _form(SongsReady ready, SongsStrings strings) {
    final ThemeData(:colorScheme, :textTheme) = Theme.of(context);
    final canType = !ready.isSending;
    final titleIsBlank = _title.text.trim().isEmpty;
    final hasBadCode =
        _hasTried &&
        _cubit.needsVenueCode &&
        VenueCode.tryParse(_code.text) == null;
    return ListView(
      key: const ValueKey('tavern_songs_list'),
      padding: const EdgeInsets.all(16),
      children: [
        Text(strings.hint),
        const SizedBox(height: 16),
        _field(
          'title_field',
          _title,
          label: strings.song,
          isEnabled: canType,
          error: titleIsBlank
              ? (_hasTried ? strings.noSong : null)
              : normalizeSongText(_title.text) == null
              ? strings.badText
              : null,
        ),
        _field(
          'artist_field',
          _artist,
          label: strings.artist,
          isEnabled: canType,
          error:
              _artist.text.trim().isNotEmpty &&
                  normalizeSongText(_artist.text) == null
              ? strings.badText
              : null,
        ),
        if (_cubit.needsVenueCode)
          _field(
            'code_field',
            _code,
            label: strings.venueCode,
            help: strings.codeUse,
            isEnabled: canType,
            isCode: true,
            error: hasBadCode ? strings.badCode : null,
          ),
        if (ready.refusal case final error?)
          Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: Semantics(
              liveRegion: true,
              child: Text(
                strings.explain(error),
                key: const ValueKey('tavern_songs_message'),
                style: TextStyle(color: colorScheme.error),
              ),
            ),
          )
        else if (_isSent)
          Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: Semantics(liveRegion: true, child: Text(strings.sent)),
          ),
        Semantics(
          identifier: 'tavern_songs_send_button',
          child: FilledButton(
            key: const ValueKey('tavern_songs_send_button'),
            onPressed: canType ? _send : null,
            child: Text(canType ? strings.send : strings.sending),
          ),
        ),
        if (ready.songs.isNotEmpty) ...[
          const SizedBox(height: 32),
          Semantics(
            header: true,
            child: Text(strings.yours, style: textTheme.titleMedium),
          ),
          for (final MySongDto(:song, :status) in ready.songs)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(switch (status) {
                .waiting => Icons.schedule,
                .played => Icons.check,
                .declined => Icons.close,
              }),
              title: Text(song.title),
              subtitle: Text(
                [?song.artist, strings.status(status)].join(' · '),
              ),
            ),
        ],
      ],
    );
  }

  Widget _field(
    String name,
    TextEditingController controller, {
    required String label,
    required bool isEnabled,
    required String? error,
    String? help,
    bool isCode = false,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 16),
    child: Semantics(
      identifier: 'tavern_songs_$name',
      child: TextField(
        key: ValueKey('tavern_songs_$name'),
        controller: controller,
        enabled: isEnabled,
        textCapitalization: isCode ? .characters : .sentences,
        autocorrect: false,
        enableSuggestions: !isCode,
        decoration: InputDecoration(
          labelText: label,
          helperText: help,
          helperMaxLines: 3,
          errorText: error,
          errorMaxLines: 3,
          border: const OutlineInputBorder(),
        ),
        onChanged: (text) => setState(() {
          _isSent = false;
          if (isCode) {
            _cubit.venueCode = text;
          }
        }),
      ),
    ),
  );
}
