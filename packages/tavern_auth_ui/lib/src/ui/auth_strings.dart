import 'package:material_ui/material_ui.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_protocol/realm_protocol.dart';

/// This package's texts. They move to `realm_l10n` once that package exists.
enum AuthStrings {
  en(
    loading: 'Loading',
    signInTitle: 'Sign in',
    signInButton: 'Sign in',
    signedOut: 'You were signed out. Please sign in again.',
    setupTitle: 'Create the admin account',
    setupIntro: 'You can add everyone else after this.',
    inviteTitle: 'Choose your password',
    inviteIntro: 'You will use it with your email to sign in.',
    confirmTitle: 'Confirm your password',
    confirmIntro: 'This keeps others out of the accounts on a shared device.',
    changeTitle: 'Change password',
    save: 'Save',
    continueButton: 'Continue',
    cancel: 'Cancel',
    retry: 'Try again',
    email: 'Email',
    password: 'Password',
    currentPassword: 'Current password',
    newPassword: 'New password',
    newPasswordHint: 'At least $minPasswordLength characters',
    showPassword: 'Show password',
    hidePassword: 'Hide password',
    signOut: 'Sign out',
    signOutFailed:
        'You are still signed in, because the server did not answer.',
    passwordChanged: 'Your password is changed.',
    onlyAdmins: 'Only an admin can open this.',
    invalidEmail:
        'Enter a valid email address, without letters such as č or ž.',
    missingPassword: 'Enter your password.',
    wrongPassword: 'This password is wrong.',
    tooShort: 'Use at least $minPasswordLength characters.',
    tooLong: 'Use at most $maxPasswordLength characters.',
    tooCommon: 'This password is easy to guess. Pick another one.',
    wrongSignIn: 'The email or the password is wrong.',
    linkEnded: 'This link has expired or was used already. Ask for a new one.',
    tooMany: 'Too many attempts. Try again in a few minutes.',
    unreachable: 'We could not reach the server. Try again.',
    noAccounts: 'This server has no accounts, because it has no database.',
    failed: 'Something went wrong. Try again.',
  ),
  sl(
    loading: 'Nalaganje',
    signInTitle: 'Prijava',
    signInButton: 'Prijava',
    signedOut: 'Vaša prijava je potekla. Prijavite se znova.',
    setupTitle: 'Ustvarite skrbniški račun',
    setupIntro: 'Vse druge lahko dodate pozneje.',
    inviteTitle: 'Izberite geslo',
    inviteIntro: 'Prijavljali se boste s tem geslom in svojim e-naslovom.',
    confirmTitle: 'Potrdite geslo',
    confirmIntro: 'Tako na skupni napravi drugi ne morejo do računov.',
    changeTitle: 'Spremeni geslo',
    save: 'Shrani',
    continueButton: 'Naprej',
    cancel: 'Prekliči',
    retry: 'Poskusi znova',
    email: 'E-naslov',
    password: 'Geslo',
    currentPassword: 'Trenutno geslo',
    newPassword: 'Novo geslo',
    newPasswordHint: 'Vsaj $minPasswordLength znakov',
    showPassword: 'Pokaži geslo',
    hidePassword: 'Skrij geslo',
    signOut: 'Odjava',
    signOutFailed: 'Še vedno ste prijavljeni, ker se strežnik ni odzval.',
    passwordChanged: 'Geslo je spremenjeno.',
    onlyAdmins: 'To lahko odpre samo skrbnik.',
    invalidEmail: 'Vnesite veljaven e-naslov, brez črk, kot sta č in ž.',
    missingPassword: 'Vnesite geslo.',
    wrongPassword: 'Geslo ni pravilno.',
    tooShort: 'Geslo naj ima vsaj $minPasswordLength znakov.',
    tooLong: 'Geslo naj ima največ $maxPasswordLength znakov.',
    tooCommon: 'To geslo je lahko uganiti. Izberite drugo.',
    wrongSignIn: 'E-naslov ali geslo ni pravilno.',
    linkEnded: 'Povezava je potekla ali pa je že uporabljena. Prosite za novo.',
    tooMany: 'Preveč poskusov. Poskusite znova čez nekaj minut.',
    unreachable: 'Strežnik ni dosegljiv. Poskusite znova.',
    noAccounts: 'Ta strežnik nima računov, ker nima podatkovne baze.',
    failed: 'Nekaj je šlo narobe. Poskusite znova.',
  );

  const AuthStrings({
    required this.loading,
    required this.signInTitle,
    required this.signInButton,
    required this.signedOut,
    required this.setupTitle,
    required this.setupIntro,
    required this.inviteTitle,
    required this.inviteIntro,
    required this.confirmTitle,
    required this.confirmIntro,
    required this.changeTitle,
    required this.save,
    required this.continueButton,
    required this.cancel,
    required this.retry,
    required this.email,
    required this.password,
    required this.currentPassword,
    required this.newPassword,
    required this.newPasswordHint,
    required this.showPassword,
    required this.hidePassword,
    required this.signOut,
    required this.signOutFailed,
    required this.passwordChanged,
    required this.onlyAdmins,
    required this.invalidEmail,
    required this.missingPassword,
    required this.wrongPassword,
    required this.tooShort,
    required this.tooLong,
    required this.tooCommon,
    required this.wrongSignIn,
    required this.linkEnded,
    required this.tooMany,
    required this.unreachable,
    required this.noAccounts,
    required this.failed,
  });

  final String loading;
  final String signInTitle;
  final String signInButton;
  final String signedOut;
  final String setupTitle;
  final String setupIntro;
  final String inviteTitle;
  final String inviteIntro;
  final String confirmTitle;
  final String confirmIntro;
  final String changeTitle;
  final String save;
  final String continueButton;
  final String cancel;
  final String retry;
  final String email;
  final String password;
  final String currentPassword;
  final String newPassword;
  final String newPasswordHint;
  final String showPassword;
  final String hidePassword;
  final String signOut;
  final String signOutFailed;
  final String passwordChanged;
  final String onlyAdmins;
  final String invalidEmail;
  final String missingPassword;
  final String wrongPassword;
  final String tooShort;
  final String tooLong;
  final String tooCommon;
  final String wrongSignIn;
  final String linkEnded;
  final String tooMany;
  final String unreachable;
  final String noAccounts;
  final String failed;

  /// The texts in the language of the device, or in English.
  static AuthStrings of(BuildContext context) =>
      values.asNameMap()[View.of(context)
          .platformDispatcher
          .locale
          .languageCode] ??
      en;

  /// Why a new password is refused.
  String passwordProblem(PasswordProblem problem) => switch (problem) {
    .tooShort => tooShort,
    .tooLong => tooLong,
    .tooCommon => tooCommon,
  };

  /// What to tell the person about [error].
  String explain(ApiError error) => switch (error.code) {
    .rateLimited => tooMany,
    .networkError || .serviceUnavailable => unreachable,
    _ => failed,
  };
}
