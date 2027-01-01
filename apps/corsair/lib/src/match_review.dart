import 'package:corsair_review/corsair_review.dart';
import 'package:corsair_table/corsair_table.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:realm_ui/realm_ui.dart';

/// Keeps the review of the match on the table below it.
class MatchReviewScope extends StatelessWidget {
  /// Creates a [MatchReviewScope].
  const MatchReviewScope({required this.child, super.key});

  /// Has a table with [buildMatchReview].
  final Widget child;

  @override
  Widget build(BuildContext context) =>
      BlocProvider(create: (_) => MatchReviewCubit(), child: child);
}

/// The review of the player at the bottom of the table.
Widget buildMatchReview(
  BuildContext context,
  TableActive replay, {
  required bool isCompact,
}) {
  final table = context.read<TableCubit>();
  VoidCallback? playFromHere({required bool bothSides}) => table.canPlayFromHere
      ? () {
          RealmToasts.of(context).show(
            'The decks are in the same order as in the match. This try does '
            'not count.',
          );
          table.playFromHere(bothSides: bothSides);
        }
      : null;
  return MatchReviewPanel(
    catalog: table.catalog,
    record: replay.replayRecord!,
    seat: replay.bottomSeat,
    name: replay.bottomHandle,
    isYou: replay.ownSeat == replay.bottomSeat,
    step: replay.replayStep ?? 0,
    onSeek: table.seekReplay,
    onPlayFromHere: playFromHere(bothSides: false),
    onPlayBothSides: playFromHere(bothSides: true),
    isGoldfish: table.replayIsGoldfish,
    isCompact: isCompact,
  );
}
