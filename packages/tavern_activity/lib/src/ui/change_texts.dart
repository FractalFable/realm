import 'package:tavern_core/tavern_core.dart';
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
    final feature = _feature(change?.feature);
    final table = _table(change?.table);
    final person = change?.name ?? '?';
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
      .featureOn => _in('Turned on: $feature', 'Vklopljeno: $feature'),
      .featureOff => _in('Turned off: $feature', 'Izklopljeno: $feature'),
      .featureChanged => _in('Changed: $feature', 'Spremenjeno: $feature'),
      .brandingChanged => _in(
        'Branding changed: ${change?.name ?? '?'}',
        'Podoba lokala spremenjena: ${change?.name ?? '?'}',
      ),
      .logoChanged => _in('New logo', 'Nov logotip'),
      .logoDeleted => _in('Logo removed', 'Logotip odstranjen'),
      .weeklyHoursChanged => _in(
        'Opening hours of the normal week changed',
        'Delovni čas običajnega tedna spremenjen',
      ),
      .specialDaysChanged => _in(
        'Opening hours of special days changed',
        'Delovni čas posebnih dni spremenjen',
      ),
      .tableAdded => _in('Table added: $table', 'Miza dodana: $table'),
      .tableChanged => _in('Table changed: $table', 'Miza spremenjena: $table'),
      .tableDeleted => _in('Table deleted: $table', 'Miza izbrisana: $table'),
      .tableCodeRenewed => _in(
        'New QR code for table $table',
        'Nova koda QR za mizo $table',
      ),
      .floorPlanChanged => _in('Floor plan changed', 'Tloris spremenjen'),
      .venueCodeRenewed => _in('New code for guests', 'Nova koda za goste'),
      .tillChanged => _in(
        'Till settings changed',
        'Nastavitve blagajne spremenjene',
      ),
      .staffAdded => _in('Account added: $person', 'Račun dodan: $person'),
      .staffRenamed => _in('Name changed: $person', 'Ime spremenjeno: $person'),
      .staffRoleChanged => _in(
        'Rights changed: $person',
        'Pravice spremenjene: $person',
      ),
      .staffDisabled => _in(
        'Blocked from signing in: $person',
        'Prijava onemogočena: $person',
      ),
      .staffEnabled => _in(
        'Can sign in again: $person',
        'Prijava znova omogočena: $person',
      ),
      .staffInvitedAgain => _in(
        'New invite link: $person',
        'Nova povezava z vabilom: $person',
      ),
      .idleLimitChanged => _in(
        'Sign-out time changed',
        'Čas do samodejne odjave spremenjen',
      ),
      _ => kind.name, // ActivityStrings.what has a text for the rest.
    };
  }

  /// Says more about [change], one line each.
  List<String> moreAbout(ActivityChangeDto change) {
    final oldName =
        change.oldItem?.resolve(name) ??
        change.oldName ??
        (change.oldTable == null ? null : _table(change.oldTable));
    // On the menu, only the name in another language may be different.
    final isRenamed = oldName != null && oldName != change.item?.resolve(name);
    final others = [
      for (final part in change.parts)
        if (!(part == .name && isRenamed) && part != .price)
          if (part == .name && change.item == null)
            _in('name', 'ime')
          else
            _part(part),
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
      if (change.role case final role?)
        switch (role) {
          .admin => _in('Admin', 'Skrbnik'),
          .member => _in('Not an admin', 'Ni skrbnik'),
        },
      if (change.minutes case final minutes?)
        _in('After $minutes minutes', 'Po $minutes min'),
      if (change.days.isNotEmpty) _days(change.days),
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
    .hours => _in('when it is served', 'kdaj je na voljo'),
    .range => _in('how many to pick', 'koliko jih gost izbere'),
    .options => _in('what to pick from', 'med čim gost izbira'),
    .color => _in('color', 'barva'),
    .tagline => _in('tagline', 'slogan'),
    .timeZone => _in('time zone', 'časovni pas'),
    .weatherPlace => _in('place', 'kraj'),
    .weatherSource => _in('weather service', 'vremenska služba'),
  };

  String _table(GuestTableDto? table) =>
      [table?.name ?? '?', ?table?.zone].join(', ');

  /// As the settings call it.
  String _feature(TavernFeature? feature) => switch (feature) {
    null => '?',
    .onlineOrdering => _in('Ordering at the table', 'Naročanje pri mizi'),
    .takeaway => _in('Takeaway', 'Za s seboj'),
    .venueCode => _in('Venue code', 'Koda lokala'),
    .reservations => _in('Reservations', 'Rezervacije'),
    .songRequests => _in('Song requests', 'Glasbene želje'),
    .itemOptions => _in('Choices and extras', 'Izbire in dodatki'),
    .events => _in('Events and photos', 'Dogodki in fotografije'),
    .trivia => _in('Quiz', 'Kviz'),
    .weather => _in('Weather forecast', 'Vremenska napoved'),
    .lateChecklists => _in('Late checklists', 'Zamujena opravila'),
    .happyHour => _in('Happy hour', 'Srečne urice'),
  };

  /// The first few of [days], because an admin can change many at once.
  String _days(List<DateTime> days) {
    const most = 5;
    final shown = [for (final date in days.take(most)) day(date, DateTime(0))]
        .join(', ');
    final more = days.length - most;
    return more > 0
        ? _in('$shown and $more more', '$shown in še $more')
        : shown;
  }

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
