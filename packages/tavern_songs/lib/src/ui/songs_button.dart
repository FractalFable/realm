import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';

import '../cubit/songs_cubit.dart';
import 'songs_page.dart';
import 'songs_strings.dart';

/// Opens the page where guests ask for songs. Takes no space without a table.
/// Needs a [SongsCubit] above the app's navigator.
class SongsButton extends StatelessWidget {
  /// Creates the button in the language [languageCode].
  const SongsButton({required this.languageCode, super.key});

  /// Language of the texts, such as `sl`.
  final String languageCode;

  @override
  Widget build(BuildContext context) {
    final cubit = context.watch<SongsCubit>();
    if (cubit.state is! SongsReady) {
      return const SizedBox.shrink();
    }
    return Semantics(
      identifier: 'tavern_songs_button',
      child: TextButton.icon(
        key: const ValueKey('tavern_songs_button'),
        icon: const Icon(Icons.queue_music_outlined),
        label: Text(SongsStrings.fromCode(languageCode).open),
        onPressed: () {
          // Others at the table may have asked for something meanwhile.
          unawaited(cubit.refresh());
          cubit.forgetRefusal(); // What it was about is no longer there.
          Navigator.push(
            context,
            MaterialPageRoute<void>(
              builder: (_) => SongsPage(languageCode: languageCode),
            ),
          );
        },
      ),
    );
  }
}
