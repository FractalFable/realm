import 'dart:math';

import 'package:intl/intl.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

/// Texts of guest ordering. They move to `realm_l10n` once that package exists.
enum OrderStrings {
  en(
    add: 'Add',
    choose: 'Choose',
    pickFirst: 'Make your choice first',
    soldOut: 'Sold out',
    contains: 'Contains',
    cart: 'Your order',
    open: 'View order',
    checkArrived: 'Did your order arrive? Check',
    empty: 'Your order is empty.',
    note: 'Note for the staff',
    noteHint: 'For example: no ice',
    noteTooLong: 'The note is too long.',
    pickupName: 'Your name',
    nameUse: 'We call this name when your order is ready.',
    badName: 'Please enter a name of up to $maxPickupNameLength characters.',
    venueCode: 'Code of the venue',
    codeUse: 'It is on the board here, and shows us that you are in.',
    badCode: 'Please enter the four characters from the board here.',
    wrongCode:
        'This code is wrong, or there is a new one. Please look at the board, or '
        'ask our staff.',
    codeBlocked:
        'There were too many wrong codes. Please order with our staff, or try '
        'again in ten minutes.',
    total: 'Total',
    place: 'Place order',
    sending: 'Sending your order',
    unsure:
        'We did not get an answer, so your order may or may not have arrived. '
        'Send it again to find out. You will not get it twice.',
    sendAgain: 'Send again',
    notServed:
        'Something in your order is not served at this time. '
        'Please check your order and place it again.',
    menuChanged:
        'The menu has changed: something is sold out or has a new price. '
        'Please check your order and place it again.',
    tableGone:
        'The code of your table is no longer valid. Please ask our staff.',
    takeawayBusy: 'We have a lot of takeaway orders right now. Please try again in a few minutes.',
    takeawayOff: 'We do not take takeaway orders right now.',
    refused: 'We could not take this order. Please ask our staff.',
    myOrders: 'Your orders',
    unknownTable:
        'You cannot order with this code, because it is no longer valid. '
        'Please ask our staff.',
    tableFailed: 'We could not reach the server, so you cannot order yet.',
    takeaway: 'Order here, and collect it from us.',
    takeawayClosed:
        'We are closed now. You can order to take away once we are open.',
    retry: 'Try again',
    callWaiter: 'Call the waiter',
    waiterComes: 'The waiter is on the way',
    askForBill: 'Ask for the bill',
    billComes: 'The bill is on the way',
    calledTooOften:
        'You have called several times already. Please wait a minute.',
    callFailed: 'We could not reach our staff. Please try again.',
    payOnline: 'Pay online',
    payAgain: 'Open the payment page again',
    openingPayment: 'Opening the payment page',
    bill: 'Your bill',
    noBill: 'There is no bill yet.',
    wholeTable:
        'This is the bill for your whole table. You can only pay all of it '
        'here. To split it, please ask our staff.',
    wholeOrder: 'This is the bill for your newest order. You can also pay when you collect it.',
    due: 'To pay',
    email: 'Email',
    emailUse: 'The payment service needs your address. We do not keep it.',
    badEmail: 'Please enter your email address.',
    paymentPending:
        'Somebody is paying this bill now. If you have paid, the '
        'confirmation will show here. You do not need to pay again.',
    paymentPaid: 'Your bill is paid. Thank you!',
    paymentFailed: 'The payment did not go through.',
    amountChanged: 'The bill has changed. Please check the new amount.',
    somebodyPays:
        'Somebody else is paying this bill right now. Please wait a moment.',
    paidTooOften: 'You have tried several times already. Please wait a minute.',
    paymentAway:
        'Online payment does not work right now. Please try again later, or '
        'pay with our staff.',
  ),
  sl(
    add: 'Dodaj',
    choose: 'Izberi',
    pickFirst: 'Najprej izberite',
    soldOut: 'Razprodano',
    contains: 'Vsebuje',
    cart: 'Vaše naročilo',
    open: 'Poglej naročilo',
    checkArrived: 'Je naročilo prispelo? Preveri',
    empty: 'Vaše naročilo je prazno.',
    note: 'Opomba za osebje',
    noteHint: 'Na primer: brez ledu',
    noteTooLong: 'Opomba je predolga.',
    pickupName: 'Vaše ime',
    nameUse: 'To ime pokličemo, ko je naročilo pripravljeno.',
    badName: 'Vnesite ime z največ $maxPickupNameLength znaki.',
    venueCode: 'Koda lokala',
    codeUse: 'Napisana je na tabli v lokalu, da vemo, da ste pri nas.',
    badCode: 'Vnesite štiri znake s table v lokalu.',
    wrongCode:
        'Koda ni prava ali pa je že nova. Poglejte na tablo ali vprašajte '
        'osebje.',
    codeBlocked:
        'Napačnih kod je bilo preveč. Naročite pri osebju ali poskusite znova '
        'čez deset minut.',
    total: 'Skupaj',
    place: 'Oddaj naročilo',
    sending: 'Pošiljanje naročila',
    unsure:
        'Odgovora nismo dobili, zato ne vemo, ali je naročilo prispelo. '
        'Pošljite ga znova, da preverite. Ne boste ga dobili dvakrat.',
    sendAgain: 'Pošlji znova',
    notServed:
        'Nekaj v vašem naročilu ob tem času ni na voljo. '
        'Preverite naročilo in ga oddajte znova.',
    menuChanged:
        'Meni se je spremenil: nekaj je razprodano ali ima novo ceno. '
        'Preverite naročilo in ga oddajte znova.',
    tableGone: 'Koda vaše mize ne velja več. Obrnite se na osebje.',
    takeawayBusy: 'Trenutno imamo veliko naročil za s seboj. Poskusite znova čez nekaj minut.',
    takeawayOff: 'Trenutno ne sprejemamo naročil za s seboj.',
    refused: 'Tega naročila nismo mogli sprejeti. Obrnite se na osebje.',
    myOrders: 'Vaša naročila',
    unknownTable:
        'S to kodo ne morete naročiti, ker ne velja več. '
        'Obrnite se na osebje.',
    tableFailed: 'Strežnik ni dosegljiv, zato še ne morete naročiti.',
    takeaway: 'Naročite tukaj in prevzemite pri nas.',
    takeawayClosed: 'Zdaj smo zaprti. Za s seboj lahko naročite, ko odpremo.',
    retry: 'Poskusi znova',
    callWaiter: 'Pokliči natakarja',
    waiterComes: 'Natakar prihaja',
    askForBill: 'Prosi za račun',
    billComes: 'Račun prihaja',
    calledTooOften: 'Klicali ste že večkrat. Počakajte minuto.',
    callFailed: 'Osebja nismo mogli poklicati. Poskusite znova.',
    payOnline: 'Plačaj na spletu',
    payAgain: 'Znova odpri stran za plačilo',
    openingPayment: 'Odpiranje strani za plačilo',
    bill: 'Vaš račun',
    noBill: 'Računa še ni.',
    wholeTable:
        'To je račun za celo mizo. Tukaj ga lahko plačate samo v celoti. Če '
        'ga želite razdeliti, se obrnite na osebje.',
    wholeOrder:
        'To je račun za vaše zadnje naročilo. Plačate lahko tudi ob prevzemu.',
    due: 'Za plačilo',
    email: 'E-pošta',
    emailUse: 'Naslov potrebuje plačilna storitev. Mi ga ne shranimo.',
    badEmail: 'Vnesite svoj e-poštni naslov.',
    paymentPending:
        'Ta račun nekdo pravkar plačuje. Če ste že plačali, se bo potrditev '
        'pokazala tukaj. Ni vam treba plačati znova.',
    paymentPaid: 'Račun je plačan. Hvala!',
    paymentFailed: 'Plačilo ni uspelo.',
    amountChanged: 'Račun se je spremenil. Preverite novi znesek.',
    somebodyPays: 'Ta račun pravkar plačuje nekdo drug. Počakajte trenutek.',
    paidTooOften: 'Poskusili ste že večkrat. Počakajte minuto.',
    paymentAway:
        'Spletno plačilo trenutno ne deluje. Poskusite pozneje ali plačajte '
        'pri osebju.',
  ),
  de(
    add: 'Hinzufügen',
    choose: 'Auswählen',
    pickFirst: 'Bitte zuerst auswählen',
    soldOut: 'Ausverkauft',
    contains: 'Enthält',
    cart: 'Ihre Bestellung',
    open: 'Bestellung ansehen',
    checkArrived: 'Ist die Bestellung angekommen? Prüfen',
    empty: 'Ihre Bestellung ist leer.',
    note: 'Hinweis für das Personal',
    noteHint: 'Zum Beispiel: ohne Eis',
    noteTooLong: 'Der Hinweis ist zu lang.',
    pickupName: 'Ihr Name',
    nameUse: 'Wir rufen diesen Namen auf, wenn Ihre Bestellung fertig ist.',
    badName:
        'Bitte geben Sie einen Namen mit höchstens $maxPickupNameLength '
        'Zeichen ein.',
    venueCode: 'Code des Lokals',
    codeUse:
        'Er steht hier auf der Tafel und zeigt uns, dass Sie bei uns sind.',
    badCode: 'Bitte geben Sie die vier Zeichen von der Tafel im Lokal ein.',
    wrongCode:
        'Dieser Code ist falsch, oder es gibt einen neuen. Bitte schauen Sie '
        'auf die Tafel oder fragen Sie unser Personal.',
    codeBlocked:
        'Es gab zu viele falsche Codes. Bitte bestellen Sie beim Personal, '
        'oder versuchen Sie es in zehn Minuten noch einmal.',
    total: 'Summe',
    place: 'Bestellung abschicken',
    sending: 'Bestellung wird gesendet',
    unsure:
        'Wir haben keine Antwort bekommen und wissen nicht, ob Ihre '
        'Bestellung angekommen ist. Senden Sie sie noch einmal, um es zu '
        'erfahren. Sie bekommen sie nicht doppelt.',
    sendAgain: 'Noch einmal senden',
    notServed:
        'Etwas in Ihrer Bestellung gibt es um diese Zeit nicht. '
        'Bitte prüfen Sie Ihre Bestellung und schicken Sie sie noch einmal.',
    menuChanged:
        'Die Karte hat sich geändert: Etwas ist ausverkauft oder hat einen '
        'neuen Preis. Bitte prüfen Sie Ihre Bestellung und schicken Sie sie '
        'noch einmal ab.',
    tableGone:
        'Der Code Ihres Tisches gilt nicht mehr. Bitte fragen Sie unser '
        'Personal.',
    takeawayBusy:
        'Wir haben gerade viele Bestellungen zum Mitnehmen. Bitte versuchen '
        'Sie es in ein paar Minuten noch einmal.',
    takeawayOff: 'Wir nehmen gerade keine Bestellungen zum Mitnehmen an.',
    refused:
        'Wir konnten diese Bestellung nicht annehmen. Bitte fragen Sie unser '
        'Personal.',
    myOrders: 'Ihre Bestellungen',
    unknownTable:
        'Mit diesem Code können Sie nicht bestellen, weil er nicht mehr gilt. '
        'Bitte fragen Sie unser Personal.',
    tableFailed:
        'Der Server ist nicht erreichbar, deshalb können Sie noch nicht '
        'bestellen.',
    takeaway: 'Bestellen Sie hier und holen Sie es bei uns ab.',
    takeawayClosed:
        'Wir haben gerade geschlossen. Zum Mitnehmen können Sie bestellen, '
        'sobald wir geöffnet haben.',
    retry: 'Noch einmal versuchen',
    callWaiter: 'Bedienung rufen',
    waiterComes: 'Die Bedienung kommt',
    askForBill: 'Um die Rechnung bitten',
    billComes: 'Die Rechnung kommt',
    calledTooOften:
        'Sie haben schon mehrmals gerufen. Bitte warten Sie eine Minute.',
    callFailed:
        'Wir konnten unser Personal nicht erreichen. Bitte versuchen Sie es '
        'noch einmal.',
    payOnline: 'Online bezahlen',
    payAgain: 'Zahlungsseite noch einmal öffnen',
    openingPayment: 'Zahlungsseite wird geöffnet',
    bill: 'Ihre Rechnung',
    noBill: 'Es gibt noch keine Rechnung.',
    wholeTable:
        'Das ist die Rechnung für Ihren ganzen Tisch. Hier können Sie sie nur '
        'vollständig bezahlen. Wenn Sie sie teilen möchten, fragen Sie bitte '
        'unser Personal.',
    wholeOrder:
        'Das ist die Rechnung für Ihre letzte Bestellung. Sie können auch '
        'beim Abholen bezahlen.',
    due: 'Zu zahlen',
    email: 'E-Mail',
    emailUse:
        'Der Zahlungsdienst braucht Ihre Adresse. Wir speichern sie nicht.',
    badEmail: 'Bitte geben Sie Ihre E-Mail-Adresse ein.',
    paymentPending:
        'Diese Rechnung wird gerade bezahlt. Wenn Sie schon bezahlt haben, '
        'erscheint die Bestätigung hier. Sie müssen nicht noch einmal '
        'bezahlen.',
    paymentPaid: 'Ihre Rechnung ist bezahlt. Vielen Dank!',
    paymentFailed: 'Die Zahlung hat nicht geklappt.',
    amountChanged:
        'Die Rechnung hat sich geändert. Bitte prüfen Sie den neuen Betrag.',
    somebodyPays:
        'Jemand anderes bezahlt diese Rechnung gerade. Bitte warten Sie einen '
        'Moment.',
    paidTooOften:
        'Sie haben es schon mehrmals versucht. Bitte warten Sie eine Minute.',
    paymentAway:
        'Online bezahlen geht gerade nicht. Bitte versuchen Sie es später '
        'noch einmal, oder bezahlen Sie beim Personal.',
  ),
  it(
    add: 'Aggiungi',
    choose: 'Scegli',
    pickFirst: 'Prima fai la tua scelta',
    soldOut: 'Esaurito',
    contains: 'Contiene',
    cart: 'Il tuo ordine',
    open: 'Vedi ordine',
    checkArrived: 'Il tuo ordine è arrivato? Controlla',
    empty: 'Il tuo ordine è vuoto.',
    note: 'Nota per il personale',
    noteHint: 'Per esempio: senza ghiaccio',
    noteTooLong: 'La nota è troppo lunga.',
    pickupName: 'Il tuo nome',
    nameUse: 'Chiamiamo questo nome quando il tuo ordine è pronto.',
    badName: 'Inserisci un nome di massimo $maxPickupNameLength caratteri.',
    venueCode: 'Codice del locale',
    codeUse: 'È sulla lavagna del locale e ci conferma che sei qui da noi.',
    badCode: 'Inserisci i quattro caratteri scritti sulla lavagna del locale.',
    wrongCode:
        'Questo codice è sbagliato oppure ce n’è uno nuovo. Guarda la lavagna '
        'o chiedi al personale.',
    codeBlocked:
        'Troppi codici sbagliati. Ordina dal personale oppure riprova tra '
        'dieci minuti.',
    total: 'Totale',
    place: 'Invia ordine',
    sending: 'Invio dell’ordine',
    unsure:
        'Non abbiamo ricevuto risposta, quindi non sappiamo se il tuo ordine '
        'è arrivato. Invialo di nuovo per scoprirlo. Non lo riceverai due '
        'volte.',
    sendAgain: 'Invia di nuovo',
    notServed:
        'Qualcosa nel tuo ordine non è disponibile a quest’ora. '
        'Controlla il tuo ordine e invialo di nuovo.',
    menuChanged:
        'Il menù è cambiato: qualcosa è esaurito o ha un nuovo prezzo. '
        'Controlla il tuo ordine e invialo di nuovo.',
    tableGone:
        'Il codice del tuo tavolo non è più valido. Chiedi al personale.',
    takeawayBusy:
        'In questo momento abbiamo molti ordini da asporto. Riprova tra '
        'qualche minuto.',
    takeawayOff: 'In questo momento non accettiamo ordini da asporto.',
    refused: 'Non abbiamo potuto accettare questo ordine. Chiedi al personale.',
    myOrders: 'I tuoi ordini',
    unknownTable:
        'Non puoi ordinare con questo codice, perché non è più valido. Chiedi '
        'al personale.',
    tableFailed:
        'Il server non è raggiungibile, quindi non puoi ancora ordinare.',
    takeaway: 'Ordina qui e ritira da noi.',
    takeawayClosed:
        'Ora siamo chiusi. Potrai ordinare da asporto quando saremo aperti.',
    retry: 'Riprova',
    callWaiter: 'Chiama il cameriere',
    waiterComes: 'Il cameriere sta arrivando',
    askForBill: 'Chiedi il conto',
    billComes: 'Il conto sta arrivando',
    calledTooOften: 'Hai già chiamato più volte. Aspetta un minuto.',
    callFailed: 'Non siamo riusciti ad avvisare il personale. Riprova.',
    payOnline: 'Paga online',
    payAgain: 'Riapri la pagina di pagamento',
    openingPayment: 'Apertura della pagina di pagamento',
    bill: 'Il tuo conto',
    noBill: 'Non c’è ancora nessun conto.',
    wholeTable:
        'Questo è il conto di tutto il tavolo. Qui puoi pagarlo solo per '
        'intero. Per dividerlo, chiedi al personale.',
    wholeOrder:
        'Questo è il conto del tuo ultimo ordine. Puoi pagare anche al '
        'ritiro.',
    due: 'Da pagare',
    email: 'E-mail',
    emailUse:
        'Il servizio di pagamento ha bisogno del tuo indirizzo. Noi non lo '
        'conserviamo.',
    badEmail: 'Inserisci il tuo indirizzo e-mail.',
    paymentPending:
        'Qualcuno sta pagando questo conto. Se hai già pagato, la conferma '
        'apparirà qui. Non devi pagare di nuovo.',
    paymentPaid: 'Il conto è pagato. Grazie!',
    paymentFailed: 'Il pagamento non è riuscito.',
    amountChanged: 'Il conto è cambiato. Controlla il nuovo importo.',
    somebodyPays: 'Qualcun altro sta pagando questo conto. Aspetta un momento.',
    paidTooOften: 'Hai già provato più volte. Aspetta un minuto.',
    paymentAway:
        'Il pagamento online al momento non funziona. Riprova più tardi '
        'oppure paga dal personale.',
  ),
  hr(
    add: 'Dodaj',
    choose: 'Odaberi',
    pickFirst: 'Najprije odaberite',
    soldOut: 'Rasprodano',
    contains: 'Sadrži',
    cart: 'Vaša narudžba',
    open: 'Pogledaj narudžbu',
    checkArrived: 'Je li narudžba stigla? Provjeri',
    empty: 'Vaša narudžba je prazna.',
    note: 'Napomena za osoblje',
    noteHint: 'Na primjer: bez leda',
    noteTooLong: 'Napomena je preduga.',
    pickupName: 'Vaše ime',
    nameUse: 'Ovo ime prozivamo kad je narudžba spremna.',
    badName: 'Unesite ime s najviše $maxPickupNameLength znakova.',
    venueCode: 'Kod lokala',
    codeUse: 'Napisan je na ploči u lokalu, da znamo da ste kod nas.',
    badCode: 'Unesite četiri znaka s ploče u lokalu.',
    wrongCode:
        'Kod nije točan ili već postoji novi. Pogledajte na ploču ili pitajte '
        'osoblje.',
    codeBlocked:
        'Bilo je previše netočnih kodova. Naručite kod osoblja ili pokušajte '
        'ponovno za deset minuta.',
    total: 'Ukupno',
    place: 'Pošalji narudžbu',
    sending: 'Slanje narudžbe',
    unsure:
        'Nismo dobili odgovor pa ne znamo je li narudžba stigla. Pošaljite je '
        'ponovno da provjerite. Nećete je dobiti dvaput.',
    sendAgain: 'Pošalji ponovno',
    notServed:
        'Nešto u vašoj narudžbi trenutačno nije dostupno. '
        'Provjerite narudžbu i pošaljite je ponovno.',
    menuChanged:
        'Jelovnik se promijenio: nešto je rasprodano ili ima novu cijenu. '
        'Provjerite narudžbu i pošaljite je ponovno.',
    tableGone: 'Kod vašeg stola više ne vrijedi. Obratite se osoblju.',
    takeawayBusy:
        'Trenutačno imamo puno narudžbi za van. Pokušajte ponovno za nekoliko '
        'minuta.',
    takeawayOff: 'Trenutačno ne primamo narudžbe za van.',
    refused: 'Ovu narudžbu nismo mogli primiti. Obratite se osoblju.',
    myOrders: 'Vaše narudžbe',
    unknownTable:
        'S ovim kodom ne možete naručiti jer više ne vrijedi. Obratite se '
        'osoblju.',
    tableFailed: 'Poslužitelj nije dostupan pa još ne možete naručiti.',
    takeaway: 'Naručite ovdje i preuzmite kod nas.',
    takeawayClosed: 'Sada smo zatvoreni. Za van možete naručiti kad otvorimo.',
    retry: 'Pokušaj ponovno',
    callWaiter: 'Pozovi konobara',
    waiterComes: 'Konobar dolazi',
    askForBill: 'Zatraži račun',
    billComes: 'Račun stiže',
    calledTooOften: 'Zvali ste već nekoliko puta. Pričekajte minutu.',
    callFailed: 'Nismo mogli pozvati osoblje. Pokušajte ponovno.',
    payOnline: 'Plati online',
    payAgain: 'Ponovno otvori stranicu za plaćanje',
    openingPayment: 'Otvaranje stranice za plaćanje',
    bill: 'Vaš račun',
    noBill: 'Još nema računa.',
    wholeTable:
        'Ovo je račun za cijeli stol. Ovdje ga možete platiti samo u '
        'cijelosti. Ako ga želite podijeliti, obratite se osoblju.',
    wholeOrder:
        'Ovo je račun za vašu posljednju narudžbu. Možete platiti i pri '
        'preuzimanju.',
    due: 'Za platiti',
    email: 'E-pošta',
    emailUse: 'Adresu treba usluga za plaćanje. Mi je ne spremamo.',
    badEmail: 'Unesite svoju adresu e-pošte.',
    paymentPending:
        'Netko upravo plaća ovaj račun. Ako ste već platili, potvrda će se '
        'pojaviti ovdje. Ne morate platiti ponovno.',
    paymentPaid: 'Račun je plaćen. Hvala!',
    paymentFailed: 'Plaćanje nije uspjelo.',
    amountChanged: 'Račun se promijenio. Provjerite novi iznos.',
    somebodyPays: 'Netko drugi upravo plaća ovaj račun. Pričekajte trenutak.',
    paidTooOften: 'Pokušali ste već nekoliko puta. Pričekajte minutu.',
    paymentAway:
        'Online plaćanje trenutačno ne radi. Pokušajte kasnije ili platite '
        'kod osoblja.',
  );

  const OrderStrings({
    required this.add,
    required this.choose,
    required this.pickFirst,
    required this.soldOut,
    required this.contains,
    required this.cart,
    required this.open,
    required this.checkArrived,
    required this.empty,
    required this.note,
    required this.noteHint,
    required this.noteTooLong,
    required this.pickupName,
    required this.nameUse,
    required this.badName,
    required this.venueCode,
    required this.codeUse,
    required this.badCode,
    required this.wrongCode,
    required this.codeBlocked,
    required this.total,
    required this.place,
    required this.sending,
    required this.unsure,
    required this.sendAgain,
    required this.notServed,
    required this.menuChanged,
    required this.tableGone,
    required this.takeawayBusy,
    required this.takeawayOff,
    required this.refused,
    required this.myOrders,
    required this.unknownTable,
    required this.tableFailed,
    required this.takeaway,
    required this.takeawayClosed,
    required this.retry,
    required this.callWaiter,
    required this.waiterComes,
    required this.askForBill,
    required this.billComes,
    required this.calledTooOften,
    required this.callFailed,
    required this.payOnline,
    required this.payAgain,
    required this.openingPayment,
    required this.bill,
    required this.noBill,
    required this.wholeTable,
    required this.wholeOrder,
    required this.due,
    required this.email,
    required this.emailUse,
    required this.badEmail,
    required this.paymentPending,
    required this.paymentPaid,
    required this.paymentFailed,
    required this.amountChanged,
    required this.somebodyPays,
    required this.paidTooOften,
    required this.paymentAway,
  });

  /// Label of the button that puts an item in the cart.
  final String add;

  /// Label of the button that opens the choices of an item.
  final String choose;

  /// Shown until the guest has picked what an item needs.
  final String pickFirst;

  /// Shown at an option that nobody can have now.
  final String soldOut;

  /// Label before the allergens of an option.
  final String contains;

  /// Title of the cart page.
  final String cart;

  /// Label of the bar that opens the cart.
  final String open;

  /// Label of the same bar after there was no answer.
  final String checkArrived;

  /// Shown when nothing is left in the cart.
  final String empty;

  /// Label of the note.
  final String note;

  /// Example of a note.
  final String noteHint;

  /// Shown under a note that the server would refuse.
  final String noteTooLong;

  /// Label of the name of a guest who collects the order.
  final String pickupName;

  /// Says what the name is for.
  final String nameUse;

  /// Shown under a name that the server would refuse.
  final String badName;

  /// Label of the field for the code that shows that a guest is here.
  final String venueCode;

  /// Says where the guest finds the code, and what it is for.
  final String codeUse;

  /// Shown under a text that cannot be a code.
  final String badCode;

  /// Shown when it is not the code of the venue, or no longer.
  final String wrongCode;

  /// Shown after too many wrong codes.
  final String codeBlocked;

  /// Label before the total.
  final String total;

  /// Label of the button that orders.
  final String place;

  /// Read aloud while the order is on its way.
  final String sending;

  /// Shown after there was no answer.
  final String unsure;

  /// Label of the button that sends the same order again.
  final String sendAgain;

  /// Shown when the order came too early or too late for something in it.
  final String notServed;

  /// Shown when the menu is not what the guest saw.
  final String menuChanged;

  /// Shown when the table got a new code in the meantime.
  final String tableGone;

  /// Shown when too many takeaway orders wait.
  final String takeawayBusy;

  /// Shown when the venue has stopped taking takeaway orders.
  final String takeawayOff;

  /// Shown when the server refused for any other reason.
  final String refused;

  /// Title of the page with the guest's orders.
  final String myOrders;

  /// Shown on the menu when the scanned code belongs to no table.
  final String unknownTable;

  /// Shown on the menu when the table could not be loaded.
  final String tableFailed;

  /// Shown on the menu to guests without a table.
  final String takeaway;

  /// Shown there instead while the venue is closed.
  final String takeawayClosed;

  /// Label of the button that looks for the table again.
  final String retry;

  /// Label of the button that calls the waiter.
  final String callWaiter;

  /// Label of the same button until the waiter has been there.
  final String waiterComes;

  /// Label of the button that asks for the bill.
  final String askForBill;

  /// Label of the same button until the bill has come.
  final String billComes;

  /// Shown when the server holds the table back for a while.
  final String calledTooOften;

  /// Shown when a call failed for any other reason.
  final String callFailed;

  /// Label of the button that opens the payment page.
  final String payOnline;

  /// Label of the same button while a payment is open.
  final String payAgain;

  /// Read aloud while the payment page is on its way.
  final String openingPayment;

  /// Title of the page with the bill.
  final String bill;

  /// Shown there without a bill.
  final String noBill;

  /// Says whose bill it is.
  final String wholeTable;

  /// The same for a takeaway order.
  final String wholeOrder;

  /// Label before what is left to pay.
  final String due;

  /// Label of the email address.
  final String email;

  /// Says what the address is for.
  final String emailUse;

  /// Shown under an address that is none.
  final String badEmail;

  /// Shown while a payment is open.
  final String paymentPending;

  /// Shown after the payment has arrived.
  final String paymentPaid;

  /// Shown after a payment that failed.
  final String paymentFailed;

  /// Shown when something else is due by now.
  final String amountChanged;

  /// Shown when another guest was first.
  final String somebodyPays;

  /// Shown when the server holds the table back for a while.
  final String paidTooOften;

  /// Shown when the payment service cannot be reached.
  final String paymentAway;

  /// The texts for [languageCode], or the English ones.
  static OrderStrings fromCode(String languageCode) =>
      values.asNameMap()[languageCode] ?? en;

  /// Names a table, such as `Table 12, Terrace`, or who collects the order.
  String table(GuestTableDto table) => [
    switch (this) {
      en when table.isTakeaway => 'Takeaway: ${table.name}',
      sl when table.isTakeaway => 'Za s seboj: ${table.name}',
      de when table.isTakeaway => 'Zum Mitnehmen: ${table.name}',
      it when table.isTakeaway => 'Da asporto: ${table.name}',
      hr when table.isTakeaway => 'Za van: ${table.name}',
      en => 'Table ${table.name}',
      sl => 'Miza ${table.name}',
      de => 'Tisch ${table.name}',
      it => 'Tavolo ${table.name}',
      hr => 'Stol ${table.name}',
    },
    ?table.zone,
  ].join(', ');

  /// Names an order by its [number].
  String order(int number) => switch (this) {
    en => 'Order $number',
    sl => 'Naročilo $number',
    de => 'Bestellung $number',
    it => 'Ordine $number',
    hr => 'Narudžba $number',
  };

  /// Says that staff have taken [line] off its order, with its options, because
  /// the same item can be there twice.
  String removed(OrderLineDto line) {
    final what = [
      '${line.quantity} × ${line.name.resolve(name)}',
      for (final option in line.options) option.resolve(name),
    ].join(', ');
    return switch (this) {
      en => 'Removed: $what',
      sl => 'Odstranjeno: $what',
      de => 'Entfernt: $what',
      it => 'Tolto: $what',
      hr => 'Uklonjeno: $what',
    };
  }

  /// Says where [order] stands.
  String status(OrderDto order) => switch ((this, order.status)) {
    (en, .ready) when order.table.isTakeaway => 'Ready to collect',
    (en, .served) when order.table.isTakeaway => 'Collected',
    (sl, .ready) when order.table.isTakeaway => 'Pripravljeno za prevzem',
    (sl, .served) when order.table.isTakeaway => 'Prevzeto',
    (de, .ready) when order.table.isTakeaway => 'Abholbereit',
    (de, .served) when order.table.isTakeaway => 'Abgeholt',
    (it, .ready) when order.table.isTakeaway => 'Pronto per il ritiro',
    (it, .served) when order.table.isTakeaway => 'Ritirato',
    (hr, .ready) when order.table.isTakeaway => 'Spremna za preuzimanje',
    (hr, .served) when order.table.isTakeaway => 'Preuzeta',
    (en, .placed) => 'Sent',
    (en, .accepted) => 'Being prepared',
    (en, .ready) => 'Ready',
    (en, .served) => 'Served',
    (en, .cancelled) => 'Cancelled',
    (sl, .placed) => 'Poslano',
    (sl, .accepted) => 'V pripravi',
    (sl, .ready) => 'Pripravljeno',
    (sl, .served) => 'Postreženo',
    (sl, .cancelled) => 'Preklicano',
    (de, .placed) => 'Gesendet',
    (de, .accepted) => 'In Zubereitung',
    (de, .ready) => 'Fertig',
    (de, .served) => 'Serviert',
    (de, .cancelled) => 'Storniert',
    (it, .placed) => 'Inviato',
    (it, .accepted) => 'In preparazione',
    (it, .ready) => 'Pronto',
    (it, .served) => 'Servito',
    (it, .cancelled) => 'Annullato',
    (hr, .placed) => 'Poslana',
    (hr, .accepted) => 'U pripremi',
    (hr, .ready) => 'Spremna',
    (hr, .served) => 'Poslužena',
    (hr, .cancelled) => 'Otkazana',
  };

  /// Says how many options of [group] a guest can pick.
  String howMany(OptionGroupDto group) => switch ((
    this,
    group.min,
    group.max,
  )) {
    (en, 0, final max) when max == group.options.length =>
      'As many as you like',
    (sl, 0, final max) when max == group.options.length => 'Kolikor želite',
    (en, 0, final max) => 'Up to $max',
    (sl, 0, final max) => 'Največ $max',
    (en, final min, final max) when min == max => 'Pick $min',
    (sl, final min, final max) when min == max => 'Izberite $min',
    (en, final min, final max) => 'Pick $min to $max',
    (sl, final min, final max) => 'Izberite od $min do $max',
    (de, 0, final max) when max == group.options.length =>
      'So viele Sie möchten',
    (de, 0, final max) => 'Bis zu $max',
    (de, final min, final max) when min == max => 'Wählen Sie $min',
    (de, final min, final max) => 'Wählen Sie $min bis $max',
    (it, 0, final max) when max == group.options.length => 'Quanti ne vuoi',
    (it, 0, final max) => 'Fino a $max',
    (it, final min, final max) when min == max => 'Scegline $min',
    (it, final min, final max) => 'Scegline da $min a $max',
    (hr, 0, final max) when max == group.options.length => 'Koliko god želite',
    (hr, 0, final max) => 'Najviše $max',
    (hr, final min, final max) when min == max => 'Odaberite $min',
    (hr, final min, final max) => 'Odaberite od $min do $max',
  };

  /// Read aloud on the button for one less of [item].
  String less(String item) => switch (this) {
    en => 'One less: $item',
    sl => 'En manj: $item',
    de => 'Eins weniger: $item',
    it => 'Uno in meno: $item',
    hr => 'Jedan manje: $item',
  };

  /// Read aloud on the button for one more of [item].
  String more(String item) => switch (this) {
    en => 'One more: $item',
    sl => 'En več: $item',
    de => 'Eins mehr: $item',
    it => 'Uno in più: $item',
    hr => 'Jedan više: $item',
  };

  /// Label of the button for a call of this [kind].
  String call(TableCallKind kind, {required bool isOpen}) => switch (kind) {
    .waiter => isOpen ? waiterComes : callWaiter,
    .bill => isOpen ? billComes : askForBill,
  };

  /// Says why a call did not reach the staff.
  String explainCall(ApiError error) => switch (error.code) {
    .rateLimited => calledTooOften,
    .notFound => tableGone,
    _ => callFailed,
  };

  /// Says how the last payment for [bill] is doing. Once more is due, one that
  /// has arrived is old news, and so is any other once nothing is due.
  String? payment(GuestBillDto bill) => switch (bill.onlinePayment) {
    .pending when bill.due.minorUnits > 0 => paymentPending,
    .failed when bill.due.minorUnits > 0 => paymentFailed,
    _ when bill.due.minorUnits == 0 => paymentPaid,
    _ => null,
  };

  /// Says why a payment did not start.
  String explainPayment(ApiError error) => switch (error) {
    ApiError(code: .conflict, fieldErrors: {'payment': _}) => somebodyPays,
    ApiError(code: .conflict) => amountChanged,
    ApiError(code: .rateLimited) => paidTooOften,
    _ => paymentAway,
  };

  /// Says why the server refused an order.
  String explain(ApiError error) => switch (error) {
    ApiError(fieldErrors: {'takeaway': 'busy'}) => takeawayBusy,
    ApiError(fieldErrors: {'takeaway': 'closed'}) => takeawayClosed,
    ApiError(fieldErrors: {'takeaway': _}) => takeawayOff,
    ApiError(fieldErrors: {'venueCode': 'missing'}) => badCode,
    ApiError(fieldErrors: {'venueCode': 'blocked'}) => codeBlocked,
    ApiError(fieldErrors: {'venueCode': _}) => wrongCode,
    ApiError(fieldErrors: {'items': 'notServed'}) => notServed,
    ApiError(code: .conflict) => menuChanged,
    ApiError(code: .notFound) => tableGone,
    _ => refused,
  };

  /// Formats [money] the way this language writes it.
  String price(Money money) => NumberFormat.simpleCurrency(
    locale: name,
    name: money.currencyCode,
    decimalDigits: money.decimalDigits,
  ).format(money.minorUnits / pow(10, money.decimalDigits));
}
