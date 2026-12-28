import 'package:tavern_core/tavern_core.dart';
import 'package:test/test.dart';

void main() {
  test('finds a channel and a state by their names', () {
    for (final channel in MessageChannel.values) {
      expect(MessageChannel.fromName(channel.name), channel);
    }
    for (final state in MessageState.values) {
      expect(MessageState.fromName(state.name), state);
    }
    expect(() => MessageChannel.fromName('fax'), throwsArgumentError);
    expect(() => MessageState.fromName('lost'), throwsArgumentError);
  });

  test('an email address is one that a message can go to', () {
    expect(normalizeGuestEmail(' Ana@Example.com '), 'ana@example.com');
    expect(normalizeGuestEmail("o'a+b@a.b.example"), "o'a+b@a.b.example");
    for (final bad in [
      '',
      'ana',
      'ana@example',
      'ana@example.',
      'ana@@example.com',
      'a,b@example.com',
      'ana@example.com,bor@example.com',
      '<ana@example.com>',
      'ana@example.com\nBcc: b@example.com',
      '${'a' * 250}@example.com',
    ]) {
      expect(normalizeGuestEmail(bad), isNull, reason: bad);
    }
  });

  test('a country code is up to three digits', () {
    for (final typed in ['386', '+386', '00386', ' +386 ']) {
      expect(normalizeCountryCode(typed), '386');
    }
    for (final bad in ['', '0', '+', '1234', 'SI', '+0386']) {
      expect(normalizeCountryCode(bad), isNull, reason: bad);
    }
  });

  test('knows who can send text messages', () {
    for (final fine in ['Example 1', '1A', '+15550100123', '15550']) {
      expect(isSmsSender(fine), isTrue, reason: fine);
    }
    for (final bad in [
      '',
      'Twelve chars',
      'Café',
      '+1',
      '040 123 456',
      'MG${'a' * 32}',
    ]) {
      expect(isSmsSender(bad), isFalse, reason: bad);
    }
    expect(isTwilioService('MG${'a' * 32}'), isTrue);
    expect(isTwilioAccount('AC${'a' * 32}'), isTrue);
    for (final bad in [
      '',
      'SK${'a' * 32}',
      'AC${'a' * 31}',
      '../${'a' * 31}',
    ]) {
      expect(isTwilioAccount(bad), isFalse, reason: bad);
      expect(isTwilioService(bad), isFalse, reason: bad);
    }
  });

  test('a phone number gets its country', () {
    for (final (phone, country, expected) in [
      ('+15550100123', '386', '+15550100123'),
      ('0015550100123', '386', '+15550100123'),
      ('031555010', '386', '+38631555010'),
      ('31555010', '386', '+38631555010'),
      ('5550100123', '1', '+15550100123'),
      ('15550100123', '1', '+15550100123'),
      ('3335550100', '39', '+393335550100'),
      ('0555010', '39', '+390555010'),
      ('0701234567', '225', '+2250701234567'),
      ('06301234567', '36', '+36301234567'),
      ('301234567', '36', '+36301234567'),
      ('89015550100', '7', '+79015550100'),
      ('9015550100', '7', '+79015550100'),
      ('80291234567', '375', '+375291234567'),
      ('861234567', '370', '+37061234567'),
      ('061234567', '370', '+37061234567'),
      ('0190123456', '229', '+2290190123456'),
      ('+386031555010', '386', '+38631555010'), // From +386 (0)31.
      ('00386031555010', '386', '+38631555010'),
      ('+390555010', '39', '+390555010'),
      ('+15550100123', '1', '+15550100123'),
    ]) {
      expect(internationalPhone(phone, countryCode: country), expected);
    }
  });

  test('every language can write about a reservation', () {
    final at = DateTime.utc(2026, 6, 19, 19, 30);
    expect(
      {
        for (final one in GuestLanguage.values)
          one.name: one.reservationMoment(at),
      },
      {
        'en': 'Fri 19 June, 19:30',
        'sl': 'pet. 19. 6., 19:30',
        'de': 'Fr., 19.6., 19:30',
        'it': 'ven 19/6, 19:30',
        'hr': 'pet., 19. 6., 19:30',
      },
    );
    expect(GuestLanguage.en.reservationPeople(1), '1 person');
    expect(
      [
        for (final n in [1, 2, 3, 5, 12]) GuestLanguage.sl.reservationPeople(n),
      ],
      ['1 oseba', '2 osebi', '3 osebe', '5 oseb', '12 oseb'],
    );
    expect(
      [
        for (final n in [1, 2, 5, 12]) GuestLanguage.hr.reservationPeople(n),
      ],
      ['1 osoba', '2 osobe', '5 osoba', '12 osoba'],
    );
  });
}
