import 'dart:async';
import 'dart:math' as math;

import 'package:corsair_art/corsair_art.dart';
import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_looks/corsair_looks.dart';
import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

import '../ui/card_tile.dart';
import '../ui/energy_pool.dart';
import 'card_picture_actions.dart';

/// Lets the player choose how the table looks. With [catalog] and [pickLeader],
/// a Leader can have a look of its own. [pickLeader] lets the player choose one
/// of the Leaders and returns its ID.
Future<void> showLooksPage(
  BuildContext context,
  PlayerLooks looks, {
  CardCatalog? catalog,
  Future<String?> Function(BuildContext context, List<CardDefinition> leaders)?
  pickLeader,
}) => showRealmPage(
  context: context,
  canDismiss: true, // Everything is kept at once.
  builder: (_) =>
      _LooksPage(looks: looks, catalog: catalog, pickLeader: pickLeader),
);

class const _LooksPage({
  required final PlayerLooks looks,
  required final CardCatalog? catalog,
  required final Future<String?> Function(
    BuildContext context,
    List<CardDefinition> leaders,
  )?
  pickLeader,
}) extends StatefulWidget {
  @override
  State<_LooksPage> createState() => _LooksPageState();
}

class _LooksPageState extends State<_LooksPage> {
  /// The Leader whose look is being changed, or `null` for that of a side.
  String? _leader;
  bool _isMine = true;

  /// Whether the arrow of the preview has no target yet: after its color for
  /// that was chosen. After a style was chosen it is on its target, as in the
  /// tiles, because only there it has everything, such as the cross.
  bool _isAiming = false;

  /// Which border is being changed.
  BorderPlace _place = .waiting;

  /// How often the player has chosen how it looks who has to act.
  int _shifts = 0;

  /// What is being added now, or what went wrong with it.
  LookKind? _adding;
  ({LookKind kind, String text})? _problem;

  final _scroll = ScrollController();

  PlayerLooks get _looks => widget.looks;
  PlayerLook get _look => _looks.look;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  /// What is being changed: that of a Leader or of a side.
  LeaderLook get _part =>
      _look.leaders[_leader] ?? _look.sideLook(isMine: _isMine);
  set _part(LeaderLook part) => _looks.look = switch (_leader) {
    final leader? => _look.withLeader(leader, part),
    null => _look.withSideLook(part, isMine: _isMine),
  };

  /// The table of the preview, with the Leader whose look is being changed on
  /// the side of the player.
  PlayerLook get _sample =>
      _leader == null ? _look : _look.withSideLook(_part, isMine: true);

  /// An attack of the side that is being changed.
  Widget get _preview => _Preview(
    look: _sample,
    isAiming: _isAiming,
    isMyAttack: _isMine,
    shifts: _shifts,
  );

  void _choose(LookKind kind, LookDesign? design) {
    setState(() => _problem = null);
    _part = _part.copyWith(side: _part.side.change(kind, design));
  }

  /// Shows the choices for a Leader or a side, from the first one on. Each has
  /// others, so the place in those of before means nothing.
  void _show({String? leader, bool isMine = true}) {
    if (_scroll.hasClients) _scroll.jumpTo(0);
    setState(() {
      _leader = leader;
      _isMine = isMine;
      _isAiming = false;
      _problem = null;
    });
  }

  /// The Leader with [number] in words. This pack can lack it.
  String _nameOf(String number) =>
      widget.catalog?[number]?.nameWithId ?? number;

  Future<void> _addLeader() async {
    final numbers = <String>{};
    final id = await widget.pickLeader?.call(context, [
      for (final card in widget.catalog?.manifest.cards ?? <CardDefinition>[])
        if (card.type == .leader &&
            numbers.add(PlayerLook.leaderNumber(card.id)))
          card,
    ]);
    if (id == null || !mounted) return;
    final number = PlayerLook.leaderNumber(id);
    if (!_look.leaders.containsKey(number)) {
      // It begins as the own side is.
      _looks.look = _look.withLeader(number, _look.sideLook(isMine: true));
    }
    _show(leader: number);
  }

  void _removeLeader(String number) {
    _show();
    _looks.look = _look.withLeader(number, null);
  }

  Future<void> _add(LookKind kind) async {
    if (_adding != null) return;
    void tell(String text) =>
        setState(() => _problem = (kind: kind, text: text));
    if (_looks.picturesFor(kind).length >= kind.maxPictures) {
      return tell(_tooMany(kind));
    }
    final (leader, isMine) = (_leader, _isMine);
    setState(() => _problem = null);
    final file = await _looks.files.pick();
    // Only one at a time. This asks after the choice, because an old browser
    // does not tell that none was chosen, and the player can then ask again.
    if (file == null || !mounted || _adding != null) return;
    setState(() => _adding = kind);
    String? added;
    try {
      final (:result, :id) = switch (file.bytes) {
        final bytes? => await _looks.add(bytes, kind),
        null => (result: AddedPicture.unreadable, id: ''),
      };
      if (result == .added) {
        added = id;
        _looks.look = switch (_look.leaders[leader]) {
          final part? => _look.withLeader(
            leader!,
            part.copyWith(side: part.side.change(kind, OwnPicture(id))),
          ),
          // The Leader can have lost its look by now.
          null when leader != null => _look,
          null => _look.withSide(
            _look.side(isMine: isMine).change(kind, OwnPicture(id)),
            isMine: isMine,
          ),
        };
      } else if (mounted) {
        tell(switch (result) {
          .tooMany => _tooMany(kind),
          .noRoom =>
            'This device has no room for the picture. Delete another one '
                'first.',
          _ => '"${file.name}" is not a picture that can be shown here.',
        });
      }
    } finally {
      if (mounted) setState(() => _adding = null);
    }
    if (added != null && mounted) await _crop(added, kind);
  }

  Future<void> _crop(String id, LookKind kind) async {
    final crop = await showCropDialog(
      context,
      image: _looks.imageOf(id),
      shape: _shapeOf(kind),
      crop: _looks.cropOf(id),
      note: kind == .mat
          ? 'On another screen, a bit more or less of it can show.'
          : null,
    );
    if (crop != null && mounted) {
      final isKept = _looks.crop(id, crop);
      setState(
        () => _problem = isKept
            ? null
            : (
                kind: kind,
                text:
                    'This device has no room to remember how you cropped it. '
                    'Delete another picture first.',
              ),
      );
    }
  }

  /// How wide the place of a picture is for its height. That of a mat is about
  /// the one of the table on this screen.
  double _shapeOf(LookKind kind) {
    if (kind == .sleeve) return 1 / BoardCardTile.ratio;
    final screen = MediaQuery.sizeOf(context);
    final half = screen.width > screen.height ? 4.48 : 1.4;
    return _look.isOneMat ? half / 2 : half;
  }

  static String _tooMany(LookKind kind) =>
      'You can keep ${kind.maxPictures} pictures here. Choose one of them and '
      'delete it first.';

  Future<void> _delete(String id) async {
    final isSure = await showRealmDialog<bool>(
      context: context,
      builder: (context) => RealmDialog(
        maxWidth: 400,
        title: const Text('Delete this picture?'),
        content: const Text('It is deleted only here in the app.'),
        actions: [
          named(
            'corsair_look_keep_picture',
            (key) => RealmButton.quiet(
              key: key,
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Keep it'),
            ),
          ),
          named(
            'corsair_look_delete_picture_yes',
            (key) => RealmButton.danger(
              key: key,
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Delete'),
            ),
          ),
        ],
      ),
    );
    if (isSure ?? false) {
      if (mounted) setState(() => _problem = null);
      _looks.remove(id);
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _looks,
    builder: (context, _) => RealmPage(
      key: const ValueKey('corsair_looks_page'),
      topBar: const RealmTopBar(
        backKey: ValueKey('corsair_looks_back'),
        title: Text('Look of the table'),
      ),
      child: SampleLookScope(
        look: _sample,
        child: LayoutBuilder(
          builder: (context, box) {
            final options = _options(context);
            if (box.maxWidth >= 900) {
              return Row(
                crossAxisAlignment: .stretch,
                children: [
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Center(child: _preview),
                    ),
                  ),
                  SizedBox(
                    width: math.max(440, box.maxWidth * 0.36),
                    child: ColoredBox(
                      color: context.colors.surface,
                      child: SingleChildScrollView(
                        controller: _scroll,
                        padding: const EdgeInsets.all(24),
                        child: options,
                      ),
                    ),
                  ),
                ],
              );
            }
            final preview = Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 460),
                  child: _preview,
                ),
              ),
            );
            // On a phone on its side, the preview would leave no room.
            final isHigh = box.maxHeight >= 560;
            return Column(
              crossAxisAlignment: .stretch,
              children: [
                if (isHigh) preview,
                Expanded(
                  child: SingleChildScrollView(
                    controller: _scroll,
                    child: Column(
                      crossAxisAlignment: .stretch,
                      children: [
                        if (!isHigh) preview,
                        Padding(
                          padding: const EdgeInsets.all(16),
                          child: options,
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    ),
  );

  Widget _options(BuildContext context) {
    final soft = context.texts.small.copyWith(color: context.colors.inkSoft);
    final hasMat = _look.mine.mat != null || _look.theirs.mat != null;
    final leader = _leader;
    return Column(
      crossAxisAlignment: .stretch,
      spacing: 12,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final isMine in const [true, false])
              named(
                isMine ? 'corsair_look_mine' : 'corsair_look_theirs',
                (key) => RealmChip(
                  key: key,
                  selected: leader == null && _isMine == isMine,
                  onSelected: (_) => _show(isMine: isMine),
                  child: Text(isMine ? 'My side' : "Bot's side"),
                ),
              ),
            for (final number in _look.leaders.keys)
              named(
                'corsair_look_leader_$number',
                (key) => RealmChip(
                  key: key,
                  selected: leader == number,
                  onSelected: (_) => _show(leader: number),
                  child: Text(_nameOf(number)),
                ),
              ),
            if (widget.catalog?.words.leader case final word?
                when widget.pickLeader != null)
              named(
                'corsair_look_add_leader',
                (key) => RealmChip.action(
                  key: key,
                  icon: const Icon(RealmIcons.add),
                  onPressed: () => unawaited(_addLeader()),
                  child: Text('Add a $word'),
                ),
              ),
          ],
        ),
        if (leader != null) ...[
          Text(
            'Whoever plays ${_nameOf(leader)} on this device has this playmat, '
            'these sleeves, and this arrow: you or the bot. Opponents online '
            'see it on your side, too.',
          ),
          Align(
            alignment: .centerLeft,
            child: named(
              'corsair_look_remove_leader',
              (key) => RealmButton.outline(
                key: key,
                onPressed: () => _removeLeader(leader),
                icon: const Icon(RealmIcons.delete),
                child: const Text('Remove this look'),
              ),
            ),
          ),
          _heading(context, 'Playmat'),
          ..._designs(context, .mat),
          _heading(context, 'Sleeves'),
          ..._designs(context, .sleeve),
          ..._arrow(context, soft),
        ] else ...[
          Text(
            _isMine
                ? 'Opponents online see this side, too, with your own pictures.'
                : 'For the other side when no other person plays it. Opponents '
                      'online have their own look.',
          ),
          _switch(
            'corsair_look_others_pictures',
            'Show pictures of other players',
            note: 'Those that they use online as a playmat or sleeves.',
            value: _look.showsOthersPictures,
            onChanged: (value) =>
                _looks.look = _look.copyWith(showsOthersPictures: value),
          ),
          _heading(context, 'Playmat'),
          if (!_isMine && _look.isOneMat)
            const Text('Your own playmat covers the whole table.')
          else
            ..._designs(context, .mat),
          _switch(
            'corsair_look_one_mat',
            'My playmat covers the whole table',
            note: 'Not where the other side has its own: online, or by its Leader.',
            value: _look.isOneMat,
            onChanged: (value) => _looks.look = _look.copyWith(isOneMat: value),
          ),
          if (hasMat) ...[
            const Text('How clearly playmats show'),
            _slider(
              'corsair_look_strength',
              'How clearly playmats show',
              value: _look.matStrength,
              max: PlayerLook.maxStrength,
              onChanged: (value) =>
                  _looks.look = _look.copyWith(matStrength: value),
            ),
          ],
          _switch(
            'corsair_look_places',
            'Mark empty places for cards',
            value: _look.showsPlaces,
            onChanged: (value) =>
                _looks.look = _look.copyWith(showsPlaces: value),
          ),
          _heading(context, 'Sleeves'),
          ..._designs(context, .sleeve),
          ..._arrow(context, soft),
          // How the bot aims is not seen.
          if (_isMine) ...[
            const Text('Color while you aim'),
            ArrowColors(
              name: 'aim',
              label: 'Color while you aim',
              chosen: _look.aimColor,
              onChosen: (color) {
                setState(() => _isAiming = true);
                _looks.look = _look.copyWith(aimColor: color);
              },
            ),
          ],
          _switch(
            'corsair_look_arrow_above',
            'Arrow over the bar of the battle',
            note:
                'Otherwise it goes below the powers, which stay readable. '
                'Where no bar is between the cards, as on a phone or while '
                'only the cards show, this changes nothing.',
            value: _look.isArrowAbove,
            onChanged: (value) =>
                _looks.look = _look.copyWith(isArrowAbove: value),
          ),
          ..._signs(context, soft),
          _heading(context, 'Who has to act'),
          Text(
            'What you see on the side of the player who acts, and how it goes '
            'over to the other side. Choose one to see it in the preview.',
            style: soft,
          ),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              for (final style in PriorityStyle.values)
                LookTile(
                  id: 'corsair_look_priority_${style.name}',
                  label: 'Who has to act: ${style.label}',
                  text: style.label,
                  size: const Size(150, 72),
                  isChosen: _look.priority == style,
                  onPressed: () {
                    setState(() => _shifts++);
                    _looks.look = _look.copyWith(priority: style);
                  },
                  child: _PrioritySample(style),
                ),
            ],
          ),
          _heading(context, 'Borders'),
          ..._borders(context),
          _heading(context, 'Blockers'),
          Text(
            'The shape of the glow around a card that can block.',
            style: soft,
          ),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              for (final shape in BlockShape.values)
                LookTile(
                  id: 'corsair_look_block_${shape.name}',
                  label: 'Blockers: ${shape.label}',
                  text: shape.label,
                  size: const Size(108, 108),
                  isChosen: _look.blockShape == shape,
                  onPressed: () =>
                      _looks.look = _look.copyWith(blockShape: shape),
                  child: _GlowSample(_look.borderOf(.waiting), shape: shape),
                ),
            ],
          ),
          _heading(context, 'Particles'),
          Text('Over a card with a button on it.', style: soft),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              for (final style in SparkStyle.values)
                LookTile(
                  id: 'corsair_look_sparks_${style.name}',
                  label: 'Particles: ${style.label}',
                  text: style.label,
                  size: const Size(108, 108),
                  isChosen: _look.sparks == style,
                  onPressed: () => _looks.look = _look.copyWith(sparks: style),
                  child: _SparksSample(style),
                ),
            ],
          ),
          const OwnCardPicturesList(),
        ],
      ],
    );
  }

  /// The arrow of what is being changed.
  List<Widget> _arrow(BuildContext context, TextStyle soft) => [
    _heading(context, 'Attack arrow'),
    Text(
      _leader != null
          ? 'For the attacks from its side.'
          : _isMine
          ? 'For your own attacks.'
          : "For the bot's attacks.",
      style: soft,
    ),
    for (final hasPower in const [false, true]) ...[
      if (hasPower) const Text('Powers'),
      Wrap(
        spacing: 10,
        runSpacing: 10,
        children: [
          for (final style in ArrowStyle.values)
            if ((style.power != null) == hasPower)
              LookTile(
                id: 'corsair_look_arrow_${style.name}',
                label: 'Attack arrow: ${style.label}',
                text: style.label,
                size: const Size(108, 62),
                isChosen: _part.arrow == style,
                onPressed: () {
                  setState(() => _isAiming = false);
                  _part = _part.withArrow(style);
                },
                child: _ArrowSample(_part.withArrow(style), isMine: _isMine),
              ),
        ],
      ),
    ],
    const Text('Color on a target'),
    ArrowColors(
      name: 'arrow',
      label: 'Color on a target',
      chosen: _part.arrowColor,
      hasOwn: _part.arrow.power != null,
      onChosen: (color) {
        setState(() => _isAiming = false);
        _part = _part.copyWith(arrowColor: color);
      },
    ),
  ];

  List<Widget> _signs(BuildContext context, TextStyle soft) {
    final words = widget.catalog?.words ?? const GameWords();
    final hasPicture = EnergyPictureScope.maybeOf(context) != null;
    return [
      _heading(context, 'Signs on cards'),
      const Text('All signs and labels at once'),
      Wrap(
        spacing: 10,
        runSpacing: 10,
        children: [
          for (final set in SignSet.values)
            LookTile(
              id: 'corsair_look_set_${set.name}',
              label: 'All signs and labels: ${set.label}',
              text: set.label,
              size: const Size(130, 64),
              isChosen: _look.signSet == set,
              onPressed: () => _looks.look = _look.withSet(set),
              child: _SetSample(set),
            ),
        ],
      ),
      const Text('Labels, such as for a new keyword'),
      Wrap(
        spacing: 10,
        runSpacing: 10,
        children: [
          for (final style in LabelStyle.values)
            LookTile(
              id: 'corsair_look_labels_${style.name}',
              label: 'Labels: ${style.label}',
              text: style.label,
              size: const Size(108, 50),
              isChosen: _look.labels == style,
              onPressed: () => _looks.look = _look.copyWith(labels: style),
              child: _LabelSample(style, text: '+Rush'),
            ),
        ],
      ),
      for (final sign in CardSign.values) ...[
        Text(switch (sign) {
          .energy => 'A card that can take ${words.energy}',
          .counter => 'A card that you can use as a ${words.counter}',
          .target => 'A card that you can choose',
          .block => 'A card that can block',
          .chosen => 'A card that you have chosen',
        }),
        if (sign == .block)
          _switch(
            'corsair_look_block_sign',
            'Show a shield on it',
            note: 'The label ${words.keyword(.blocker)} is there either way.',
            value: _look.showsBlockSign,
            onChanged: (value) =>
                _looks.look = _look.copyWith(showsBlockSign: value),
          ),
        // A choice that changes nothing on the table would look broken.
        if (sign != .block || _look.showsBlockSign)
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              for (final style in sign.styles)
                if (style != .picture || hasPicture)
                  LookTile(
                    id: 'corsair_look_sign_${style.name}',
                    // Each set has one of the same name for every sign.
                    label: 'Sign for ${sign.name}: ${style.label}',
                    text: style.label,
                    size: const Size(84, 84),
                    isChosen: _look.signOf(sign) == style,
                    onPressed: () => _looks.look = _look.withSign(style),
                    child: _SignSample(style, word: words.counter),
                  ),
            ],
          ),
      ],
    ];
  }

  /// The choices for the border of [_place].
  List<Widget> _borders(BuildContext context) {
    // Nothing is held where a button gives it.
    final hasPool = _look.energyGiving.hasPool;
    final place = _place == .energy && !hasPool ? BorderPlace.waiting : _place;
    final energy = (widget.catalog?.words ?? const GameWords()).energy;
    final look = _look.borderOf(place);
    // A thin line, or loose pieces, have no color and do not move.
    void choose(BorderLook look) => _looks.look = _look.withBorder(
      place,
      place != .counter && look.style == null ? const BorderLook() : look,
    );
    // What is held is there for a moment only, so it does not start with a rest.
    void chooseStyle(GlowStyle? style) => choose(
      place == .energy && look.style == null
          ? BorderLook(style: style, isSteady: true)
          : look.withStyle(style),
    );
    return [
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final other in BorderPlace.values)
            if (other != .energy || hasPool)
              named(
                'corsair_look_border_${other.name}',
                (key) => RealmChip(
                  key: key,
                  selected: place == other,
                  onSelected: (_) => setState(() => _place = other),
                  child: Text(
                    other == .energy ? '$energy in hand' : other.label,
                  ),
                ),
              ),
        ],
      ),
      Text(
        place == .energy
            ? 'Around a card at the mouse or finger while you hold $energy.'
            : place.note,
        style: context.texts.small.copyWith(color: context.colors.inkSoft),
      ),
      SizedBox(
        height: 190,
        child: _GlowSample(
          look,
          place: place,
          giving: _look.energyGiving,
          width: 92,
          isMoving: true,
        ),
      ),
      Wrap(
        spacing: 10,
        runSpacing: 10,
        children: [
          for (final style in [
            if (place.plain != null) null,
            ...GlowStyle.values,
          ])
            LookTile(
              id: 'corsair_look_glow_${style?.name ?? 'plain'}',
              label: '${place.label} border: ${style?.label ?? place.plain}',
              text: style?.label ?? place.plain!,
              size: const Size(108, 108),
              isChosen: look.style == style,
              onPressed: () => chooseStyle(style),
              child: _GlowSample(
                look.withStyle(style),
                place: place,
                giving: _look.energyGiving,
              ),
            ),
        ],
      ),
      if (place == .waiting || place == .counter || look.style != null) ...[
        const Text('Color'),
        ArrowColors(
          name: 'border',
          label: 'Color of the border',
          hasOwn: true,
          chosen: look.color ?? .own,
          onChosen: (color) => choose(look.withColor(color)),
        ),
        _switch(
          'corsair_look_border_steady',
          'Moves all the time',
          note: 'Otherwise it rests for a moment after each beat.',
          value: look.isSteady,
          onChanged: (value) => choose(look.steady(isSteady: value)),
        ),
      ],
    ];
  }

  static Widget _heading(BuildContext context, String text) => Padding(
    padding: const EdgeInsets.only(top: 12),
    child: Semantics(
      header: true,
      child: Text(text, style: context.texts.title),
    ),
  );

  static Widget _switch(
    String id,
    String label, {
    required bool value,
    required ValueChanged<bool> onChanged,
    String? note,
  }) => named(
    id,
    (key) => RealmSwitchTile(
      key: key,
      padding: .zero,
      title: Text(label),
      subtitle: note == null ? null : Text(note),
      value: value,
      onChanged: onChanged,
    ),
  );

  static Widget _slider(
    String id,
    String label, {
    required int value,
    required int max,
    required ValueChanged<int> onChanged,
  }) => named(
    id,
    (key) => RealmSlider(
      key: key,
      label: label,
      value: value,
      max: max,
      onChanged: onChanged,
    ),
  );

  List<Widget> _designs(BuildContext context, LookKind kind) {
    final design = _part.side[kind];
    final color = design is DrawnDesign ? design.color : LookColor.ocean;
    final what = kind == .mat ? 'Playmat' : 'Sleeves';
    final size = kind == .mat ? const Size(108, 62) : const Size(56, 78);
    Widget tile(
      String id,
      String label, {
      required Widget child,
      required VoidCallback? onPressed,
      bool? isChosen,
    }) => LookTile(
      id: 'corsair_look_${kind.name}_$id',
      label: '$what: $label',
      text: label,
      size: size,
      isChosen: isChosen,
      onPressed: onPressed,
      child: child,
    );
    return [
      Wrap(
        spacing: 10,
        runSpacing: 10,
        children: [
          tile(
            'default',
            'Standard',
            isChosen: design == null,
            onPressed: () => _choose(kind, null),
            child: kind == .mat
                ? ColoredBox(color: context.colors.sunken)
                : ColoredBox(
                    color: context.isInk
                        ? context.colors.brandSoft
                        : context.colors.leafSoft,
                    child: Icon(
                      RealmIcons.sailboat,
                      size: 20,
                      color: context.isInk
                          ? context.colors.brand
                          : context.colors.leaf,
                    ),
                  ),
          ),
          for (final pattern in LookPattern.values)
            tile(
              pattern.name,
              pattern.label,
              isChosen: design is DrawnDesign && design.pattern == pattern,
              onPressed: () => _choose(kind, DrawnDesign(pattern, color)),
              child: DesignPaint(
                design: DrawnDesign(pattern, color),
                kind: kind,
              ),
            ),
          for (final (index, picture) in _looks.picturesFor(kind).indexed)
            tile(
              'picture_$index',
              'Picture ${index + 1}',
              isChosen: design is OwnPicture && design.id == picture.id,
              onPressed: () => _choose(kind, OwnPicture(picture.id)),
              child: DesignPaint(
                design: OwnPicture(picture.id),
                kind: kind,
                fallback: const Icon(RealmIcons.imageBroken),
              ),
            ),
          tile(
            'add',
            _adding == kind ? 'Adding…' : 'My picture',
            onPressed: _adding == null ? () => unawaited(_add(kind)) : null,
            child: ColoredBox(
              color: context.colors.raised,
              child: Icon(RealmIcons.add, color: context.colors.brand),
            ),
          ),
        ],
      ),
      if (_problem case (kind: final failed, :final text) when failed == kind)
        Semantics(
          liveRegion: true,
          child: Text(
            text,
            key: ValueKey('corsair_look_${kind.name}_problem'),
            style: context.texts.body.copyWith(color: context.colors.danger),
          ),
        ),
      if (design case DrawnDesign(:final pattern, :final color))
        LookColors(
          name: kind.name,
          chosen: color,
          onChosen: (color) => _choose(kind, DrawnDesign(pattern, color)),
        ),
      if (design case OwnPicture(:final id))
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            named(
              'corsair_look_${kind.name}_crop',
              (key) => RealmButton.outline(
                key: key,
                onPressed: () => unawaited(_crop(id, kind)),
                icon: const Icon(RealmIcons.sliders),
                child: const Text('Crop'),
              ),
            ),
            named(
              'corsair_look_${kind.name}_delete',
              (key) => RealmButton.outline(
                key: key,
                onPressed: () => unawaited(_delete(id)),
                icon: const Icon(RealmIcons.delete),
                child: const Text('Delete this picture'),
              ),
            ),
          ],
        ),
    ];
  }
}

/// A small arrow of one look.
class const _ArrowSample(final LeaderLook look, {required final bool isMine})
    extends StatelessWidget {
  @override
  Widget build(BuildContext context) => ColoredBox(
    color: context.colors.sunken,
    child: FittedBox(
      child: SizedBox(
        width: 216,
        height: 124,
        child: AttackArrow(
          from: () => const Rect.fromLTWH(-30, 30, 100, 140),
          to: () => const Rect.fromLTWH(128, -30, 100, 140),
          progress: kAlwaysCompleteAnimation,
          moves: kAlwaysCompleteAnimation,
          isMine: isMine,
          sample: look.arrow,
          sampleColor: look.arrowColor,
        ),
      ),
    ),
  );
}

/// Three signs of a set.
class const _SetSample(final SignSet set) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => ColoredBox(
    color: context.colors.sunken,
    child: Row(
      mainAxisAlignment: .spaceEvenly,
      children: [
        for (final sign in const <CardSign>[.block, .target, .energy])
          SignArt(
            style: set.styles.firstWhere((style) => style.sign == sign),
            size: 36,
          ),
      ],
    ),
  );
}

/// A label as on a card.
class const _LabelSample(final LabelStyle style, {required final String text})
    extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return ColoredBox(
      color: colors.sunken,
      child: Center(
        child: style == .plain
            ? DecoratedBox(
                decoration: BoxDecoration(
                  color: colors.emberSoft,
                  borderRadius: BorderRadius.circular(4),
                  border: Border.all(color: colors.ember),
                ),
                child: Padding(
                  padding: const .symmetric(horizontal: 4, vertical: 1),
                  child: Text(
                    text,
                    style: context.texts.tiny.copyWith(
                      color: colors.onEmberSoft,
                      fontWeight: .w700,
                    ),
                  ),
                ),
              )
            : CardLabel(text, style: style, mark: .speed, fontSize: 16),
      ),
    );
  }
}

/// One sign, or the edge of a card with it.
class const _SignSample(final SignStyle style, {required final String word})
    extends StatelessWidget {
  @override
  Widget build(BuildContext context) => ColoredBox(
    color: context.colors.sunken,
    child: Center(
      child: style == .edge
          ? SizedBox(
              width: 54,
              height: 76,
              child: Stack(
                children: [
                  const CardBackTile(width: 54, height: 76),
                  Positioned(
                    left: 0,
                    top: 10,
                    width: 14,
                    height: 56,
                    child: CounterMark(word: word, counter: 1000, width: 54),
                  ),
                ],
              ),
            )
          : SignArt(
              style: style,
              size: 62,
              counter: style.sign == .counter ? 1000 : 0,
            ),
    ),
  );
}

/// Two small boards, while it goes over from the upper to the lower one.
class const _PrioritySample(final PriorityStyle style) extends StatelessWidget {
  /// When most of it can be seen.
  double get _moment => switch (style) {
    .spotlight => 0.6,
    .lights => 0.5,
    .ink => 0.62,
    .page => 0.36,
    .clash => 0.45,
    .corners => 0.4,
    .cut => 0.42,
    .fire => 0.72,
    .lines => 0.5,
  };

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: context.colors.sunken,
    child: LayoutBuilder(
      builder: (context, box) => CustomPaint(
        size: box.biggest,
        painter: PriorityPainter(
          style: style,
          isBottom: true,
          shift: AlwaysStoppedAnimation(_moment),
          boardHeight: box.maxHeight / 2,
          top: 0,
          colors: priorityColorsOf(context, style),
          pixel: 1 / MediaQuery.devicePixelRatioOf(context),
        ),
      ),
    ),
  );
}

/// A card that glows. Only one [isMoving], because there are many of them.
class const _GlowSample(
  final BorderLook look, {
  final BorderPlace place = .waiting,
  final EnergyGiving giving = .boom,
  final BlockShape shape = .card,
  final double width = 48,
  final bool isMoving = false,
}) extends StatelessWidget {
  /// It is drawn in the size that it has on a table, and then made smaller.
  static const _drawn = 96.0;

  @override
  Widget build(BuildContext context) {
    final hasGlow =
        place == .waiting || place == .counter || look.style != null;
    final line = switch (place) {
      .waiting => null,
      .counter => CounterMark.bright,
      .usable => context.colors.leaf,
      .energy => HeldEnergyLayer.glowColor,
    };
    const height = _drawn * 1.4;
    Widget card = place == .energy
        ? EnergyCard(look: giving, width: _drawn)
        : const CardBackTile(width: _drawn, height: height);
    if (!hasGlow && place == .energy) {
      card = Center(
        child: SizedBox.square(
          dimension: 60,
          child: EnergyPieceArt(look: giving, index: 0),
        ),
      );
    } else if (!hasGlow) {
      card = DecoratedBox(
        position: .foreground,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: line!, width: 4),
        ),
        child: card,
      );
    }
    return ColoredBox(
      color: context.colors.sunken,
      child: Center(
        child: SizedBox(
          width: width,
          height: width * 1.4,
          child: FittedBox(
            child: RepaintBoundary(
              child: WaitingRing(
                isOn: hasGlow,
                sample: look,
                isSample: !isMoving,
                place: place,
                color: line,
                shape: shape,
                reach: _drawn * 0.16,
                corners: .circular(6),
                child: card,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A small card with particles of one style, in two colors, so that it shows
/// that they follow the card.
class const _SparksSample(final SparkStyle style) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => ColoredBox(
    color: context.colors.sunken,
    child: Center(
      child: SizedBox(
        width: 66,
        height: 92,
        child: Stack(
          fit: .expand,
          children: [
            const CardBackTile(width: 66, height: 92),
            CardSparks(sample: style, colors: const [.red, .blue]),
          ],
        ),
      ),
    ),
  );
}

/// A small table with a few cards on it, one of which attacks.
class const _Preview({
  required final PlayerLook look,

  /// Whether the attack has no target yet.
  required final bool isAiming,

  /// Whether the player attacks, and not the opponent.
  required final bool isMyAttack,

  /// With each new number, it shows how it goes over to the other player, and
  /// back.
  required final int shifts,
}) extends StatefulWidget {
  @override
  State<_Preview> createState() => _PreviewState();
}

class _PreviewState extends State<_Preview> {
  final _table = GlobalKey();
  final _attacker = GlobalKey();
  final _target = GlobalKey();

  /// Until the other player has acted.
  Timer? _shift;

  PlayerLook get look => widget.look;

  @override
  void didUpdateWidget(_Preview old) {
    super.didUpdateWidget(old);
    if (widget.shifts == old.shifts) return;
    if (_shift case final shift?) {
      // It goes back now, in the new style.
      shift.cancel();
      _shift = null;
      return;
    }
    _shift = Timer(
      const Duration(milliseconds: 1500),
      () => setState(() => _shift = null),
    );
  }

  @override
  void dispose() {
    _shift?.cancel();
    super.dispose();
  }

  /// Where the card with [key] is on the table.
  Rect? _rectOf(GlobalKey key) {
    final table = _table.currentContext?.findRenderObject();
    final card = key.currentContext?.findRenderObject();
    return card is RenderBox && table != null
        ? card.localToGlobal(.zero, ancestor: table) & card.size
        : null;
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Semantics(
      label: 'Preview of the table',
      image: true,
      child: ExcludeSemantics(
        child: AspectRatio(
          aspectRatio: 2.24, // As a table on a wide screen.
          child: Container(
            clipBehavior: .antiAlias,
            decoration: BoxDecoration(
              color: colors.sunken,
              borderRadius: BorderRadius.circular(10),
            ),
            foregroundDecoration: BoxDecoration(
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: colors.lineStrong),
            ),
            child: OnMat(
              design: look.isOneMat ? look.mine.mat : null,
              child: Stack(
                key: _table,
                fit: .expand,
                children: [
                  Column(
                    crossAxisAlignment: .stretch,
                    children: [
                      for (final isMine in const [false, true])
                        Expanded(child: _ground(context, isMine)),
                    ],
                  ),
                  LayoutBuilder(
                    builder: (context, box) => PriorityMark(
                      // The side that is shown acts.
                      seat: widget.isMyAttack == (_shift == null) ? .p1 : .p2,
                      bottomSeat: .p1,
                      boardHeight: box.maxHeight / 2,
                    ),
                  ),
                  LayoutBuilder(
                    builder: (context, box) => Column(
                      children: [
                        for (final isMine in const [false, true])
                          Expanded(
                            child: _half(context, box.maxHeight / 2, isMine),
                          ),
                      ],
                    ),
                  ),
                  AttackArrow(
                    from: () => _rectOf(_attacker),
                    to: () => _rectOf(_target),
                    progress: kAlwaysCompleteAnimation,
                    moves: kAlwaysCompleteAnimation,
                    isMine: widget.isMyAttack,
                    isSure: !widget.isAiming,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// What the cards of one side lie on.
  LookDesign? _matOf(bool isMine) =>
      look.isOneMat ? look.mine.mat : look.side(isMine: isMine).mat;

  Widget _ground(BuildContext context, bool isMine) {
    final colors = context.colors;
    final mat = _matOf(isMine);
    return OnMat(
      design: look.isOneMat ? null : mat,
      child: ColoredBox(
        color: mat != null
            ? colors.ground.withValues(alpha: look.veil)
            : colors.sunken,
      ),
    );
  }

  Widget _half(BuildContext context, double height, bool isMine) {
    final colors = context.colors;
    final isAttacking = isMine == widget.isMyAttack;
    final hasMat = _matOf(isMine) != null;
    final cardHeight = height * 0.74;
    final width = cardHeight / BoardCardTile.ratio;
    Widget back(double width) => CardBackTile(
      isMine: isMine,
      width: width,
      height: BoardCardTile.heightFor(width),
    );
    Widget card(IconData? icon, {Key? key}) => Container(
      key: key,
      width: width,
      height: cardHeight,
      decoration: BoxDecoration(
        color: icon != null
            ? colors.raised
            : look.showsPlaces
            ? hasMat
                  ? colors.ground.withValues(alpha: 0.4)
                  : colors.line.withValues(alpha: 0.28)
            : null,
        borderRadius: BorderRadius.circular(width * 0.06),
        border: icon == null ? null : Border.all(color: colors.lineStrong),
      ),
      child: icon == null
          ? null
          : Icon(icon, size: width * 0.5, color: colors.inkSoft),
    );
    return Row(
      mainAxisAlignment: .spaceEvenly,
      children: [
        back(width * 0.8),
        card(RealmIcons.shieldStar, key: isAttacking ? null : _target),
        card(RealmIcons.sword, key: isAttacking ? _attacker : null),
        card(RealmIcons.sword),
        card(null),
        card(null),
        back(width * 0.8),
      ],
    );
  }
}
