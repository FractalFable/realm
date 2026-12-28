import 'package:flutter/widgets.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_push_device/tavern_push_device.dart';

/// This package's texts. They move to `realm_l10n` once that package exists.
enum NotificationsStrings {
  en(
    title: 'Notifications on this device',
    intro:
        'New orders, guests who call, and checklists that are late, also '
        'while the app is closed. They stop when you sign out, and at the latest 12 hours after you signed '
        'in.',
    loading: 'One moment',
    retry: 'Try again',
    notOffered:
        'This server cannot send notifications yet. Whoever runs it has to '
        'set REALM_MASTER_KEY and PUBLIC_URL first.',
    blocked:
        "Notifications are blocked. Allow them for this page in the browser's "
        'settings, then open the app again.',
    needsInstall:
        'On an iPhone or iPad, tap Share in the browser, then Add to Home '
        'Screen. Open the app from there and turn notifications on.',
    none: 'This browser cannot show notifications.',
    refused:
        'That did not work. Choose Allow when the browser asks, and do not '
        'use a private window.',
    unreachable: 'We could not reach the server. Try again.',
    failed: 'Something went wrong. Try again.',
  ),
  sl(
    title: 'Obvestila na tej napravi',
    intro:
        'Nova naročila, klici gostov in zamujena opravila, tudi ko je '
        'aplikacija zaprta. '
        'Prenehajo, ko se odjavite, najpozneje pa 12 ur po prijavi.',
    loading: 'Trenutek',
    retry: 'Poskusi znova',
    notOffered:
        'Ta strežnik še ne more pošiljati obvestil. Upravitelj strežnika mora '
        'najprej nastaviti REALM_MASTER_KEY in PUBLIC_URL.',
    blocked:
        'Obvestila so blokirana. Dovolite jih za to stran v nastavitvah '
        'brskalnika in nato znova odprite aplikacijo.',
    needsInstall:
        'Na iPhonu ali iPadu v brskalniku tapnite Deli in nato Dodaj na '
        'začetni zaslon. Aplikacijo odprite od tam in vklopite obvestila.',
    none: 'Ta brskalnik ne more prikazovati obvestil.',
    refused:
        'Ni uspelo. Ko brskalnik vpraša, izberite Dovoli, in ne uporabljajte '
        'zasebnega okna.',
    unreachable: 'Strežnik ni dosegljiv. Poskusite znova.',
    failed: 'Nekaj je šlo narobe. Poskusite znova.',
  );

  const NotificationsStrings({
    required this.title,
    required this.intro,
    required this.loading,
    required this.retry,
    required this.notOffered,
    required this.blocked,
    required this.needsInstall,
    required this.none,
    required this.refused,
    required this.unreachable,
    required this.failed,
  });

  final String title;
  final String intro;
  final String loading;
  final String retry;
  final String notOffered;
  final String blocked;
  final String needsInstall;
  final String none;
  final String refused;
  final String unreachable;
  final String failed;

  /// The texts in the language of the device, or in English.
  static NotificationsStrings of(BuildContext context) =>
      values.asNameMap()[View.of(context)
          .platformDispatcher
          .locale
          .languageCode] ??
      en;

  /// Why a device with this [support] shows no notifications.
  String unsupported(PushSupport support) => switch (support) {
    .blocked => blocked,
    .needsInstall => needsInstall,
    .none || .ready => none,
  };

  /// What to tell the person about [error].
  String explain(ApiError error) => switch (error.code) {
    .networkError || .serviceUnavailable => unreachable,
    _ => failed,
  };
}
