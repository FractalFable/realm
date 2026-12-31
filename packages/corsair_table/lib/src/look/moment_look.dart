/// Something that a card does and that can be seen in more than one way.
enum CardMoment {
  /// A card goes from the hand to the table.
  play,

  /// A card on the table uses what it can do.
  effect,

  /// An Event is used.
  event,

  /// A Character is knocked out.
  knockOut,

  /// A card of the hand protects one that is attacked.
  counter,

  /// A Character takes an attack that was meant for another card.
  block,

  /// A Leader is hit and loses Life.
  life,

  /// A card gets Energy.
  energy,
}

/// How a [CardMoment] looks. The first one is how the app comes.
enum MomentStyle(final String label, final String about) {
  /// The card goes where it has to, and no more.
  plain('Plain', 'Cards move, and no more.'),

  /// Soft light.
  quiet('Quiet', 'Soft light, and nothing shakes.'),

  /// Cards are heavy, hit the table, and shake it.
  slam('Slam', 'Cards are heavy. They hit and shake the table.'),

  /// A panel of a manga, with lines and large words.
  comic('Comic', 'A manga panel with lines and large words.'),

  /// Fire, ice, or another power of the card does it.
  power('Power', 'Fire, ice, lightning and 16 more do it.'),
}
