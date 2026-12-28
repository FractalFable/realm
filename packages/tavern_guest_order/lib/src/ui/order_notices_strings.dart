import 'package:tavern_push_device/tavern_push_device.dart';

/// Texts about notifications for takeaway orders. They move to `realm_l10n` once
/// that package exists.
enum OrderNoticesStrings {
  en(
    title: 'Tell me when my order is ready',
    use: 'With a notification on this device, so you can put it away.',
    on: 'You can close this page now. We will send you a notification.',
    changing: 'One moment',
    unsure:
        'We could not reach the server yet, and keep trying. Please leave this '
        'page open.',
    refused:
        'That did not work. Choose Allow when the browser asks, and do not use '
        'a private window.',
    blocked:
        'Notifications are blocked. Allow them for this page in the settings of '
        'the browser, then open it again. Or keep this page open: it shows when '
        'your order is ready.',
    none:
        'This browser cannot send you a notification. Please keep this page '
        'open: it shows when your order is ready.',
  ),
  sl(
    title: 'Obvesti me, ko bo naročilo pripravljeno',
    use: 'Z obvestilom na tej napravi, zato jo lahko pospravite.',
    on: 'Stran lahko zdaj zaprete. Poslali vam bomo obvestilo.',
    changing: 'Trenutek',
    unsure:
        'Strežnik še ni dosegljiv. Poskušamo naprej, zato pustite to stran '
        'odprto.',
    refused:
        'Ni uspelo. Ko brskalnik vpraša, izberite Dovoli, in ne uporabljajte '
        'zasebnega okna.',
    blocked:
        'Obvestila so blokirana. Dovolite jih za to stran v nastavitvah '
        'brskalnika in jo nato znova odprite. Lahko pa jo pustite odprto: '
        'pokazala bo, ko bo naročilo pripravljeno.',
    none:
        'Ta brskalnik vam ne more poslati obvestila. Pustite to stran odprto: '
        'pokazala bo, ko bo naročilo pripravljeno.',
  ),
  de(
    title: 'Benachrichtigung, wenn die Bestellung fertig ist',
    use: 'Auf diesem Gerät. Sie können es so lange weglegen.',
    on:
        'Sie können diese Seite jetzt schließen. Wir schicken Ihnen eine '
        'Benachrichtigung.',
    changing: 'Einen Moment',
    unsure:
        'Der Server ist noch nicht erreichbar. Wir versuchen es weiter. Bitte '
        'lassen Sie diese Seite geöffnet.',
    refused:
        'Das hat nicht geklappt. Wählen Sie „Zulassen“, wenn der Browser fragt, '
        'und verwenden Sie kein privates Fenster.',
    blocked:
        'Benachrichtigungen sind blockiert. Erlauben Sie sie für diese Seite in '
        'den Einstellungen des Browsers, und öffnen Sie sie dann noch einmal. '
        'Oder lassen Sie diese Seite geöffnet: Sie zeigt, wenn Ihre Bestellung '
        'fertig ist.',
    none:
        'Dieser Browser kann Ihnen keine Benachrichtigung schicken. Bitte '
        'lassen Sie diese Seite geöffnet: Sie zeigt, wenn Ihre Bestellung '
        'fertig ist.',
  ),
  it(
    title: 'Avvisami quando il mio ordine è pronto',
    use: 'Con una notifica su questo dispositivo, così puoi metterlo via.',
    on: 'Ora puoi chiudere questa pagina. Ti manderemo una notifica.',
    changing: 'Un momento',
    unsure:
        'Il server non è ancora raggiungibile. Continuiamo a provare: lascia '
        'aperta questa pagina.',
    refused:
        'Non ha funzionato. Scegli Consenti quando il browser lo chiede, e non '
        'usare una finestra privata.',
    blocked:
        'Le notifiche sono bloccate. Consentile per questa pagina nelle '
        'impostazioni del browser, poi aprila di nuovo. Oppure lasciala aperta: '
        'mostra quando il tuo ordine è pronto.',
    none:
        'Questo browser non può mandarti una notifica. Lascia aperta questa '
        'pagina: mostra quando il tuo ordine è pronto.',
  ),
  hr(
    title: 'Obavijesti me kad narudžba bude spremna',
    use: 'Obavijest stiže na ovaj uređaj, pa ga možete spremiti.',
    on: 'Sada možete zatvoriti ovu stranicu. Poslat ćemo vam obavijest.',
    changing: 'Trenutak',
    unsure:
        'Poslužitelj još nije dostupan. Pokušavamo i dalje, pa ostavite ovu '
        'stranicu otvorenom.',
    refused:
        'Nije uspjelo. Kad preglednik pita, odaberite Dopusti i ne koristite '
        'privatni prozor.',
    blocked:
        'Obavijesti su blokirane. Dopustite ih za ovu stranicu u postavkama '
        'preglednika i zatim je ponovno otvorite. Ili je ostavite otvorenom: '
        'pokazat će kad narudžba bude spremna.',
    none:
        'Ovaj preglednik vam ne može poslati obavijest. Ostavite ovu stranicu '
        'otvorenom: pokazat će kad narudžba bude spremna.',
  );

  const OrderNoticesStrings({
    required this.title,
    required this.use,
    required this.on,
    required this.changing,
    required this.unsure,
    required this.refused,
    required this.blocked,
    required this.none,
  });

  final String title;
  final String use;
  final String on;
  final String changing;
  final String unsure;
  final String refused;
  final String blocked;
  final String none;

  /// The texts for [languageCode], or the English ones.
  static OrderNoticesStrings fromCode(String languageCode) =>
      values.asNameMap()[languageCode] ?? en;

  /// Why a device with this [support] shows no notifications. An iPhone could
  /// with the page on the Home Screen, but that has other storage, so it would
  /// not know the order.
  String unsupported(PushSupport support) =>
      support == .blocked ? blocked : none;
}
