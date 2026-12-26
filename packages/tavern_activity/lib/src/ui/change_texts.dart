import 'package:tavern_protocol/tavern_protocol.dart';

import 'activity_strings.dart';

/// Texts about what people changed.
extension ChangeTexts on ActivityStrings {
  String _in(String english, String slovenian) => switch (this) {
    .en => english,
    .sl => slovenian,
  };

  /// Says what somebody changed, such as `Added to the menu: Lager`.
  String whatChanged(ActivityKind kind, ActivityChangeDto? change) {
    final item = change?.item?.resolve(name) ?? '?';
    final off = change?.happyHour?.percentOff ?? '?';
    return switch (kind) {
      .menuItemAdded => _in(
        'Added to the menu: $item',
        'Novo na meniju: $item',
      ),
      .menuItemChanged => _in(
        'Changed on the menu: $item',
        'Spremenjeno na meniju: $item',
      ),
      .menuItemDeleted => _in(
        'Deleted from the menu: $item',
        'Izbrisano z menija: $item',
      ),
      .menuCategoryAdded => _in(
        'Category added: $item',
        'Kategorija dodana: $item',
      ),
      .menuCategoryChanged => _in(
        'Category changed: $item',
        'Kategorija spremenjena: $item',
      ),
      .menuCategoryDeleted => _in(
        'Category deleted: $item',
        'Kategorija izbrisana: $item',
      ),
      .optionGroupAdded => _in('Choices added: $item', 'Izbire dodane: $item'),
      .optionGroupChanged => _in(
        'Choices changed: $item',
        'Izbire spremenjene: $item',
      ),
      .optionGroupDeleted => _in(
        'Choices deleted: $item',
        'Izbire izbrisane: $item',
      ),
      .soldOut => _in('Sold out: $item', 'Razprodano: $item'),
      .availableAgain => _in('Available again: $item', 'Spet na voljo: $item'),
      .menuImported => _in(
        'Menu imported from a spreadsheet',
        'Meni uvožen iz preglednice',
      ),
      .happyHourAdded => _in(
        'Happy hour added: $off% off',
        'Srečne urice dodane: $off % popusta',
      ),
      .happyHourChanged => _in(
        'Happy hour changed: $off% off',
        'Srečne urice spremenjene: $off % popusta',
      ),
      .happyHourDeleted => _in(
        'Happy hour deleted: $off% off',
        'Srečne urice izbrisane: $off % popusta',
      ),
      _ => kind.name, // ActivityStrings.what has a text for the rest.
    };
  }

  /// Says more about [change], one line each.
  List<String> moreAbout(ActivityChangeDto change) {
    final oldName = change.oldItem?.resolve(name);
    // Only the name in another language may be different.
    final isRenamed = oldName != null && oldName != change.item?.resolve(name);
    final others = [
      for (final part in change.parts)
        if (!(part == .name && isRenamed) && part != .price) _part(part),
    ];
    return [
      if (isRenamed) _in('Before: $oldName', 'Prej: $oldName'),
      ?switch ((change.price, change.oldPrice)) {
        (final price?, final before?) => _in(
          'Price: ${this.price(price)}, before: ${this.price(before)}',
          'Cena: ${this.price(price)}, prej: ${this.price(before)}',
        ),
        (final price?, null) => _in(
          'Price: ${this.price(price)}',
          'Cena: ${this.price(price)}',
        ),
        (null, _) => null,
      },
      if (others.isNotEmpty)
        _in(
          'Changed: ${others.join(', ')}',
          'Spremenjeno: ${others.join(', ')}',
        ),
      if (change.counts case final counts?) ?_counts(counts),
      if (change.happyHour case final happyHour?) _hours(happyHour),
    ];
  }

  String _part(ChangedPart part) => switch (part) {
    .name => _in('name in another language', 'ime v drugem jeziku'),
    .description => _in('description', 'opis'),
    .price => _in('price', 'cena'),
    .category => _in('category', 'kategorija'),
    .allergens => _in('allergens', 'alergeni'),
    .choices => _in('choices and extras', 'izbire in dodatki'),
    .station => _in('who makes it', 'kdo pripravi'),
    .range => _in('how many to pick', 'koliko jih gost izbere'),
    .options => _in('what to pick from', 'med čim gost izbira'),
  };

  String? _counts(({int added, int changed, int removed}) counts) {
    final parts = [
      if (counts.added > 0)
        _in('New items: ${counts.added}', 'Novi izdelki: ${counts.added}'),
      if (counts.changed > 0)
        _in('changed: ${counts.changed}', 'spremenjeni: ${counts.changed}'),
      if (counts.removed > 0)
        _in('removed: ${counts.removed}', 'odstranjeni: ${counts.removed}'),
    ].join(', ');
    return parts.isEmpty
        ? null
        : '${parts[0].toUpperCase()}${parts.substring(1)}';
  }

  String _hours(HappyHourDto happyHour) {
    final names = switch (this) {
      .en => const ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'],
      .sl => const ['pon.', 'tor.', 'sre.', 'čet.', 'pet.', 'sob.', 'ned.'],
    };
    final what = happyHour.categoryIds == null
        ? _in('the whole menu', 'celoten meni')
        : _in('some categories', 'nekatere kategorije');
    return [
      for (final day in happyHour.days) names[day.index],
      '${happyHour.hours.opens}–${happyHour.hours.closes}',
      what,
    ].join(', ');
  }
}
