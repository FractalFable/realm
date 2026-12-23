import 'package:material_ui/material_ui.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

/// This package's texts. They move to `realm_l10n` once that package exists.
enum StaffStrings {
  en(
    title: 'Staff',
    loading: 'Loading',
    retry: 'Try again',
    add: 'Add someone',
    you: 'You',
    admin: 'Admin',
    invited: 'Has not opened the invite link yet',
    disabled: 'Cannot sign in',
    actions: 'Change',
    rename: 'Change name',
    makeAdmin: 'Make admin',
    makeMember: 'Remove admin rights',
    newLink: 'New invite link',
    disable: 'Block from signing in',
    enable: 'Let sign in again',
    name: 'Name',
    email: 'Email',
    adminHint: 'Can manage staff accounts',
    save: 'Save',
    cancel: 'Cancel',
    next: 'Continue',
    done: 'Done',
    makeAdminQuestion:
        'They can then manage every account, also yours. They have to sign in '
        'again.',
    makeMemberQuestion:
        'They can then no longer manage accounts. They have to sign in again.',
    newLinkQuestion:
        'Any earlier link and their password stop working, and they are signed '
        'out everywhere. With the new link they pick another password.',
    disableQuestion: 'They are signed out everywhere, and cannot sign in.',
    inviteTitle: 'Invite link',
    inviteText:
        'Let them scan this code or send them the link. It works once, for '
        '24 hours, and is shown only now.',
    qrCode: 'QR code with the invite link',
    copy: 'Copy link',
    copied: 'The link is copied.',
    idleTitle: 'Sign out after',
    idleText: 'For everyone who forgets to sign out on a shared device.',
    invalidName: 'Enter a name of up to $maxDisplayNameLength characters.',
    invalidEmail:
        'Enter a valid email address, without letters such as č or ž.',
    emailTaken: 'Someone has this address already.',
    lastAdmin: 'Someone else has to be an admin first.',
    gone: 'This has changed meanwhile. Look at the list again.',
    unreachable: 'We could not reach the server. Try again.',
    failed: 'Something went wrong. Try again.',
  ),
  sl(
    title: 'Osebje',
    loading: 'Nalaganje',
    retry: 'Poskusi znova',
    add: 'Dodaj osebo',
    you: 'Vi',
    admin: 'Skrbnik',
    invited: 'Povezave z vabilom še ni odprla',
    disabled: 'Se ne more prijaviti',
    actions: 'Spremeni',
    rename: 'Spremeni ime',
    makeAdmin: 'Dodeli skrbniške pravice',
    makeMember: 'Odvzemi skrbniške pravice',
    newLink: 'Nova povezava z vabilom',
    disable: 'Onemogoči prijavo',
    enable: 'Znova omogoči prijavo',
    name: 'Ime',
    email: 'E-naslov',
    adminHint: 'Lahko upravlja račune osebja',
    save: 'Shrani',
    cancel: 'Prekliči',
    next: 'Naprej',
    done: 'Končano',
    makeAdminQuestion:
        'Oseba bo lahko upravljala vse račune, tudi vašega. Znova se bo morala '
        'prijaviti.',
    makeMemberQuestion: 'Oseba ne bo mogla več upravljati računov. Znova se bo morala prijaviti.',
    newLinkQuestion:
        'Prejšnja povezava in geslo te osebe ne bosta več veljala in povsod bo '
        'odjavljena. Z novo povezavo si izbere drugo geslo.',
    disableQuestion: 'Oseba bo povsod odjavljena in se ne bo mogla prijaviti.',
    inviteTitle: 'Povezava z vabilom',
    inviteText:
        'Oseba naj skenira to kodo ali pa ji pošljite povezavo. Deluje enkrat, '
        '24 ur, in je prikazana samo zdaj.',
    qrCode: 'Koda QR s povezavo z vabilom',
    copy: 'Kopiraj povezavo',
    copied: 'Povezava je kopirana.',
    idleTitle: 'Samodejna odjava po',
    idleText: 'Za vse, ki se na skupni napravi pozabijo odjaviti.',
    invalidName: 'Vnesite ime z največ $maxDisplayNameLength znaki.',
    invalidEmail: 'Vnesite veljaven e-naslov, brez črk, kot sta č in ž.',
    emailTaken: 'Ta naslov že nekdo uporablja.',
    lastAdmin: 'Najprej mora biti skrbnik še nekdo drug.',
    gone: 'To se je medtem spremenilo. Znova poglejte seznam.',
    unreachable: 'Strežnik ni dosegljiv. Poskusite znova.',
    failed: 'Nekaj je šlo narobe. Poskusite znova.',
  );

  const StaffStrings({
    required this.title,
    required this.loading,
    required this.retry,
    required this.add,
    required this.you,
    required this.admin,
    required this.invited,
    required this.disabled,
    required this.actions,
    required this.rename,
    required this.makeAdmin,
    required this.makeMember,
    required this.newLink,
    required this.disable,
    required this.enable,
    required this.name,
    required this.email,
    required this.adminHint,
    required this.save,
    required this.cancel,
    required this.next,
    required this.done,
    required this.makeAdminQuestion,
    required this.makeMemberQuestion,
    required this.newLinkQuestion,
    required this.disableQuestion,
    required this.inviteTitle,
    required this.inviteText,
    required this.qrCode,
    required this.copy,
    required this.copied,
    required this.idleTitle,
    required this.idleText,
    required this.invalidName,
    required this.invalidEmail,
    required this.emailTaken,
    required this.lastAdmin,
    required this.gone,
    required this.unreachable,
    required this.failed,
  });

  final String title;
  final String loading;
  final String retry;
  final String add;
  final String you;
  final String admin;
  final String invited;
  final String disabled;
  final String actions;
  final String rename;
  final String makeAdmin;
  final String makeMember;
  final String newLink;
  final String disable;
  final String enable;
  final String name;
  final String email;
  final String adminHint;
  final String save;
  final String cancel;
  final String next;
  final String done;
  final String makeAdminQuestion;
  final String makeMemberQuestion;
  final String newLinkQuestion;
  final String disableQuestion;
  final String inviteTitle;
  final String inviteText;
  final String qrCode;
  final String copy;
  final String copied;
  final String idleTitle;
  final String idleText;
  final String invalidName;
  final String invalidEmail;
  final String emailTaken;
  final String lastAdmin;
  final String gone;
  final String unreachable;
  final String failed;

  /// The texts in the language of the device, or in English.
  static StaffStrings of(BuildContext context) =>
      values.asNameMap()[View.of(context)
          .platformDispatcher
          .locale
          .languageCode] ??
      en;

  /// Writes a number of minutes.
  String minutes(int minutes) => '$minutes min';

  /// What to show below someone's name, besides the email.
  String? status(StaffStatus status) => switch (status) {
    .invited => invited,
    .active => null,
    .disabled => disabled,
  };

  /// What to tell the admin about [error]. A change that needs another admin to
  /// be left has its own [conflict].
  String explain(ApiError error, {String? conflict}) => switch (error.code) {
    .networkError || .serviceUnavailable => unreachable,
    .conflict when conflict != null => conflict,
    .notFound || .conflict => gone,
    _ => failed,
  };
}
