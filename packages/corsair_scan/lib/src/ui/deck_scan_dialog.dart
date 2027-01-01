import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:corsair_art/corsair_art.dart';
import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:realm_ui/realm_ui.dart';

import '../cubit/scan_cubit.dart';
import '../cubit/scan_state.dart';
import '../reading/pasted_pictures.dart'
    if (dart.library.js_interop) '../reading/pasted_pictures_web.dart';
import '../reading/start_scan.dart';
import '../repositories/card_print_repository.dart';
import '../scanned_deck.dart';
import 'card_chooser_dialog.dart';
import 'scan_parts.dart';

/// Asks the player for a file, and gives what is in it, where `null` bytes are
/// a file that cannot be read. Gives `null` if they choose none.
typedef PickPicture = Future<({Uint8List? bytes})?> Function();

/// Lets the player choose a picture of a deck, shows which cards of [catalog]
/// are in it, and lets them fix what is wrong. Returns the deck, which need not
/// be legal, or `null` if they want none.
Future<DeckList?> showDeckScanDialog(
  BuildContext context, {
  required CardCatalog catalog,
  required CardPrintRepository prints,
  required PickPicture pick,
  ScanArtBuilder? art,
  StartScan startScan = startScan,
}) => showRealmDialog<DeckList>(
  context: context,
  // A tap beside the dialog would lose what the player has fixed.
  canDismiss: false,
  builder: (_) => BlocProvider(
    create: (_) =>
        ScanCubit(catalog: catalog, prints: prints, startScan: startScan),
    child: _DeckScanDialog(pick: pick, art: art),
  ),
);

class const _DeckScanDialog({
  required final PickPicture pick,
  required final ScanArtBuilder? art,
}) extends StatefulWidget {
  @override
  State<_DeckScanDialog> createState() => _DeckScanDialogState();
}

class _DeckScanDialogState extends State<_DeckScanDialog> {
  late final VoidCallback _stopListening;

  @override
  void initState() {
    super.initState();
    _stopListening = listenForPictures((bytes) {
      if (!mounted) return;
      final cubit = context.read<ScanCubit>();
      // One that is pasted by mistake must not replace what was fixed.
      if (cubit.state is ScanWaiting) unawaited(cubit.read(bytes));
    });
  }

  @override
  void dispose() {
    _stopListening();
    super.dispose();
  }

  Future<void> _pick() async {
    final cubit = context.read<ScanCubit>();
    final file = await widget.pick();
    if (file != null && !cubit.isClosed) await cubit.read(file.bytes);
  }

  @override
  Widget build(BuildContext context) => BlocBuilder<ScanCubit, ScanState>(
    builder: (context, state) => switch (state) {
      ScanWaiting(:final problem) => _dialog(
        _Waiting(problem: problem),
        cancel: 'Cancel',
        action: NamedButton(
          name: 'corsair_scan_pick',
          label: 'Choose a Picture',
          kind: RealmButton.new,
          onPressed: _pick,
          icon: RealmIcons.image,
        ),
      ),
      ScanReading(:final picture) => _dialog(
        _Reading(picture: picture),
        cancel: 'Cancel',
      ),
      ScanReady(:final picture, :final deck) => _ReadyDialog(
        picture: picture,
        deck: deck,
        art: widget.art,
      ),
    },
  );

  Widget _dialog(Widget content, {required String cancel, Widget? action}) =>
      RealmDialog(
        key: const ValueKey('corsair_scan_dialog'),
        title: const Text('Deck From a Picture'),
        fillsWidth: true,
        content: content,
        actions: [
          NamedButton(
            name: 'corsair_scan_cancel',
            label: cancel,
            kind: RealmButton.quiet,
            onPressed: () => Navigator.of(context).pop(),
          ),
          ?action,
        ],
      );
}

class const _Waiting({required final String? problem}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final RealmStyle(:colors, :texts) = RealmStyle.of(context);
    return Column(
      crossAxisAlignment: .stretch,
      mainAxisSize: .min,
      spacing: 12,
      children: [
        if (problem case final problem?)
          Semantics(
            liveRegion: true,
            child: Text(
              problem,
              key: const ValueKey('corsair_scan_problem'),
              style: texts.body.copyWith(color: colors.danger),
            ),
          ),
        const Text(
          'Take a picture that shows all cards of a deck next to each other, '
          'or a screenshot of a list with card numbers or names.',
        ),
        Text(
          canDropPictures
              ? 'You can also paste a picture with Ctrl+V, or drop it here.'
              : 'You can also paste a picture with Ctrl+V.',
          style: texts.small.copyWith(color: colors.inkSoft),
        ),
        Text(
          'The picture stays on this device. You see the deck before anything '
          'is changed.',
          style: texts.small.copyWith(color: colors.inkSoft),
        ),
      ],
    );
  }
}

class const _Reading({required final ui.Image? picture})
    extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: .min,
    spacing: 16,
    children: [
      if (picture case final picture?)
        ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * 0.4,
          ),
          child: ExcludeSemantics(child: ScanPicture(picture: picture)),
        ),
      Row(
        mainAxisAlignment: .center,
        spacing: 12,
        children: [
          const RealmSpinner(size: 22),
          Flexible(
            child: Semantics(
              liveRegion: true,
              child: const Text('Looking for cards...'),
            ),
          ),
        ],
      ),
    ],
  );
}

/// The deck, with the picture beside it where there is room.
class const _ReadyDialog({
  required final ui.Image picture,
  required final ScannedDeck deck,
  required final ScanArtBuilder? art,
}) extends StatelessWidget {
  Future<void> _addCard(BuildContext context, ScanCubit cubit) async {
    final id = await _chooseCard(context, cubit, null);
    if (id != null) cubit.addCard(id);
  }

  Future<void> _changeCard(
    BuildContext context,
    ScanCubit cubit,
    int index,
  ) async {
    final id = await _chooseCard(context, cubit, deck.cards[index]);
    if (id != null) cubit.setCard(index, id);
  }

  Future<void> _changeLeader(BuildContext context, ScanCubit cubit) async {
    final id = await showCardChooserDialog(
      context,
      catalog: cubit.catalog,
      suggested: [?deck.leader?.cardId, ...?deck.leader?.others],
      isPossible: (card) => card.type == .leader,
      art: art,
      picture: picture,
      area: deck.leader?.area,
    );
    if (id != null) cubit.setLeader(id);
  }

  Future<String?> _chooseCard(
    BuildContext context,
    ScanCubit cubit,
    ScannedCard? card,
  ) {
    final leader = cubit.catalog[deck.leader?.cardId ?? ''];
    return showCardChooserDialog(
      context,
      catalog: cubit.catalog,
      suggested: [?card?.cardId, ...?card?.others],
      isPossible: (option) =>
          option.type != .leader &&
          (leader == null || cubit.catalog.allowsInDeck(option, leader)),
      art: art,
      picture: picture,
      area: card?.area,
    );
  }

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<ScanCubit>();
    final screen = MediaQuery.sizeOf(context);
    final scale = MediaQuery.textScalerOf(context).scale(1);
    final isBeside = screen.width >= 900 * scale && screen.height >= 600;
    final cards = _Cards(
      deck: deck,
      catalog: cubit.catalog,
      tile: (index) => _CardTile(
        key: ValueKey('corsair_scan_card_$index'),
        name: '$index',
        card: deck.cards[index],
        catalog: cubit.catalog,
        picture: picture,
        art: art,
        onChange: () => unawaited(_changeCard(context, cubit, index)),
        onConfirm: () => cubit.confirm(index),
        onCopies: (copies) => cubit.setCopies(index, copies),
      ),
      leader: deck.leader == null
          ? null
          : _CardTile(
              key: const ValueKey('corsair_scan_leader'),
              name: 'leader',
              card: deck.leader!,
              catalog: cubit.catalog,
              picture: picture,
              art: art,
              onChange: () => unawaited(_changeLeader(context, cubit)),
              onConfirm: () => cubit.setLeader(deck.leader!.cardId),
              onCopies: null,
            ),
      onChooseLeader: () => unawaited(_changeLeader(context, cubit)),
      onAdd: () => unawaited(_addCard(context, cubit)),
    );
    final marked = [
      if (deck.leader case ScannedCard(isUnclear: true, :final area?)) area,
      for (final card in deck.cards)
        if (card case ScannedCard(isUnclear: true, :final area?)) area,
    ];
    final whole = ExcludeSemantics(
      child: ScanPicture(picture: picture, marked: marked),
    );
    return RealmDialog(
      key: const ValueKey('corsair_scan_dialog'),
      title: const Text('Is This the Deck?'),
      maxWidth: 1160,
      fillsWidth: true,
      scrolls: !isBeside,
      content: isBeside
          ? Row(
              crossAxisAlignment: .start,
              spacing: 20,
              children: [
                Expanded(
                  flex: 4,
                  child: Column(
                    mainAxisSize: .min,
                    crossAxisAlignment: .start,
                    spacing: 12,
                    children: [
                      Text('Your Picture', style: context.texts.name),
                      Flexible(child: whole),
                    ],
                  ),
                ),
                Expanded(flex: 6, child: SingleChildScrollView(child: cards)),
              ],
            )
          : Column(
              mainAxisSize: .min,
              crossAxisAlignment: .stretch,
              spacing: 16,
              children: [
                Text('Your Picture', style: context.texts.name),
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxHeight: math.max(160, screen.height * 0.3),
                  ),
                  child: Align(child: whole),
                ),
                cards,
              ],
            ),
      actions: [
        NamedButton(
          name: 'corsair_scan_cancel',
          label: 'Cancel',
          kind: RealmButton.quiet,
          onPressed: () => Navigator.of(context).pop(),
        ),
        NamedButton(
          name: 'corsair_scan_again',
          label: 'Another Picture',
          kind: RealmButton.quiet,
          onPressed: cubit.startOver,
        ),
        NamedButton(
          name: 'corsair_scan_use',
          label: 'Use This Deck',
          kind: RealmButton.new,
          onPressed: switch (deck.toDeckList(cubit.catalog)) {
            final deck? => () => Navigator.of(context).pop(deck),
            null => null,
          },
        ),
      ],
    );
  }
}

class const _Cards({
  required final ScannedDeck deck,
  required final CardCatalog catalog,
  required final Widget Function(int index) tile,
  required final Widget? leader,
  required final VoidCallback onChooseLeader,
  required final VoidCallback onAdd,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final RealmStyle(:colors, :texts) = RealmStyle.of(context);
    final GameRules(:minDeckSize, :maxDeckSize, :deckSizeLabel) = catalog.rules;
    final isFull = deck.size >= minDeckSize && deck.size <= maxDeckSize;
    final leaderName = catalog.words.leader;
    final unclear = deck.unclear;
    return Column(
      mainAxisSize: .min,
      crossAxisAlignment: .start,
      spacing: 12,
      children: [
        Text(
          'We Found ${deck.size}/$deckSizeLabel Cards',
          key: const ValueKey('corsair_scan_size'),
          style: texts.name.copyWith(color: isFull ? null : colors.danger),
        ),
        Text(
          switch (unclear) {
            0 when deck.leader == null =>
              'No $leaderName was found. Please choose one.',
            0 when isFull =>
              'Everything was easy to read. On the left of each is the card in '
                  'your picture, and next to it the one that we found.',
            0 when deck.size > maxDeckSize =>
              'These are too many cards. Remove what is not in your picture.',
            0 => 'Compare it with your picture. Some copies may be missing.',
            1 =>
              'We are not sure about one card. Please compare it with yours.',
            _ =>
              'We are not sure about $unclear cards. Please compare them with '
                  'yours.',
          },
          key: const ValueKey('corsair_scan_unclear'),
          style: texts.small.copyWith(color: colors.inkSoft),
        ),
        LayoutBuilder(
          builder: (context, constraints) {
            final scale = MediaQuery.textScalerOf(context).scale(1);
            final columns = math.max(1, constraints.maxWidth ~/ (300 * scale));
            final width =
                (constraints.maxWidth - 10 * (columns - 1)) / columns - 0.01;
            return Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                SizedBox(
                  width: width,
                  child:
                      leader ??
                      NamedButton(
                        name: 'corsair_scan_choose_leader',
                        label: 'Choose the $leaderName',
                        kind: RealmButton.new,
                        onPressed: onChooseLeader,
                        icon: RealmIcons.user,
                      ),
                ),
                for (var i = 0; i < deck.cards.length; i++)
                  SizedBox(width: width, child: tile(i)),
              ],
            );
          },
        ),
        NamedButton(
          name: 'corsair_scan_add',
          label: 'Add a Missing Card',
          onPressed: onAdd,
          icon: RealmIcons.add,
        ),
      ],
    );
  }
}

/// A card as it is in the picture, and which one it is.
class const _CardTile({
  required final String name,
  required final ScannedCard card,
  required final CardCatalog catalog,
  required final ui.Image picture,
  required final ScanArtBuilder? art,
  required final VoidCallback onChange,
  required final VoidCallback onConfirm,

  /// `null` for the Leader, of which there is always one.
  required final ValueChanged<int>? onCopies,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final style = RealmStyle.of(context);
    final RealmStyle(:colors, :texts) = style;
    final definition = catalog[card.cardId]!;
    final area = card.area;
    // Lines of text are much wider than cards.
    final isLine = area != null && area.width > area.height * 1.5;
    final crop = area == null
        ? null
        : ExcludeSemantics(
            child: ScanPicture(picture: picture, area: area),
          );
    final scale = MediaQuery.textScalerOf(context).scale(1);
    return DecoratedBox(
      decoration: style.plate(
        .small,
        color: colors.surface,
        line: card.isUnclear ? colors.brand : colors.line,
      ),
      child: Padding(
        padding: const .all(10),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final room = constraints.maxWidth;
            final beside = 150 * scale;
            // An unclear card needs a closer look.
            final width = card.isUnclear && room >= 2 * 92 + 18 + beside * 0.6
                ? 92.0
                : 64.0;
            final isNarrow = room < 2 * width + 18 + beside;
            // Two pictures side by side do not say which one is whose.
            Widget captioned(String caption, Widget child) => SizedBox(
              width: width,
              child: card.isUnclear && area != null
                  ? Column(
                      mainAxisSize: .min,
                      crossAxisAlignment: .start,
                      spacing: 4,
                      children: [
                        Text(caption, style: texts.name),
                        child,
                      ],
                    )
                  : child,
            );
            final controls = [
              if (card.isUnclear)
                Padding(
                  padding: const .only(left: 6),
                  child: RealmTag(
                    tone: .brand,
                    icon: const Icon(RealmIcons.warningCircle),
                    child: Text(
                      !card.isCardUnclear
                          ? 'How many?'
                          : !card.areCopiesUnclear
                          ? 'Same card?'
                          : 'Same card, and how many?',
                    ),
                  ),
                ),
              _controls(definition, texts),
            ];
            return Column(
              crossAxisAlignment: .start,
              mainAxisSize: .min,
              spacing: 6,
              children: [
                if (isLine)
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 28),
                    child: crop,
                  ),
                Row(
                  crossAxisAlignment: .start,
                  spacing: 6,
                  children: [
                    if (!isLine && crop != null) captioned('Yours', crop),
                    captioned(
                      'Our guess',
                      ScanCardFace(card: definition, art: art),
                    ),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: .start,
                        spacing: 4,
                        children: [
                          Padding(
                            padding: const .only(left: 6),
                            child: Text(
                              definition.nameWithId,
                              style: texts.small,
                            ),
                          ),
                          if (!isNarrow) ...controls,
                        ],
                      ),
                    ),
                  ],
                ),
                if (isNarrow) ...controls,
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _controls(CardDefinition definition, RealmTexts texts) => Wrap(
    crossAxisAlignment: .center,
    children: [
      if (onCopies case final onCopies?) ...[
        _button(
          'less',
          card.copies > 1
              ? 'One less of ${definition.nameWithId}'
              : 'Remove ${definition.nameWithId}',
          card.copies > 1 ? RealmIcons.minusCircle : RealmIcons.delete,
          () => onCopies(card.copies - 1),
        ),
        Text(
          '${card.copies}',
          key: ValueKey('corsair_scan_copies_$name'),
          semanticsLabel: '${card.copies} copies',
          style: texts.name,
        ),
        _button(
          'more',
          'One more of ${definition.nameWithId}',
          RealmIcons.plusCircle,
          () => onCopies(card.copies + 1),
        ),
      ],
      if (card.isUnclear) ...[
        NamedButton(
          name: 'corsair_scan_confirm_$name',
          label: card.isCardUnclear ? 'Yes, the Same' : 'The Number Is Right',
          kind: RealmButton.quiet,
          onPressed: onConfirm,
        ),
        if (card.isCardUnclear)
          NamedButton(
            name: 'corsair_scan_change_$name',
            label: 'No, Choose Another',
            kind: RealmButton.quiet,
            onPressed: onChange,
          ),
      ],
      if (!card.isCardUnclear)
        _button(
          'change',
          'Not ${definition.nameWithId}? Choose another card',
          RealmIcons.edit,
          onChange,
        ),
    ],
  );

  Widget _button(
    String kind,
    String tooltip,
    IconData icon,
    VoidCallback onPressed,
  ) => Semantics(
    identifier: 'corsair_scan_${kind}_$name',
    child: RealmIconButton(
      key: ValueKey('corsair_scan_${kind}_$name'),
      tooltip: tooltip,
      onPressed: onPressed,
      icon: Icon(icon),
    ),
  );
}
