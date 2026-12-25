import 'package:cupertino_ui/cupertino_ui.dart'
    show CupertinoLocalizations, DefaultCupertinoLocalizations;
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

/// What Flutter's own controls say in the guest's language, mostly to screen
/// readers. Flutter's translations into 80 languages would make the app a tenth
/// larger, so these are only the texts that guests can meet, copied from there.
class SystemLabels extends DefaultMaterialLocalizations {
  const SystemLabels._({
    required this.backButtonTooltip,
    required this.closeButtonTooltip,
    required this.alertDialogLabel,
    required this.dialogLabel,
    required this.bottomSheetLabel,
    required this.modalBarrierDismissLabel,
    required this.cutButtonLabel,
    required this.copyButtonLabel,
    required this.pasteButtonLabel,
    required this.selectAllButtonLabel,
  });

  /// Loads the labels. Other languages than those here get English ones.
  static const delegates = <LocalizationsDelegate<Object>>[
    _Delegate(),
    _CupertinoDelegate(),
  ];

  static const _english = SystemLabels._(
    backButtonTooltip: 'Back',
    closeButtonTooltip: 'Close',
    alertDialogLabel: 'Alert',
    dialogLabel: 'Dialog',
    bottomSheetLabel: 'Bottom sheet',
    modalBarrierDismissLabel: 'Dismiss',
    cutButtonLabel: 'Cut',
    copyButtonLabel: 'Copy',
    pasteButtonLabel: 'Paste',
    selectAllButtonLabel: 'Select all',
  );

  static const _byLanguage = {
    'sl': SystemLabels._(
      backButtonTooltip: 'Nazaj',
      closeButtonTooltip: 'Zapri',
      alertDialogLabel: 'Opozorilo',
      dialogLabel: 'Pogovorno okno',
      bottomSheetLabel: 'Razdelek na dnu zaslona',
      modalBarrierDismissLabel: 'Opusti',
      cutButtonLabel: 'Izreži',
      copyButtonLabel: 'Kopiraj',
      pasteButtonLabel: 'Prilepi',
      selectAllButtonLabel: 'Izberi vse',
    ),
    'de': SystemLabels._(
      backButtonTooltip: 'Zurück',
      closeButtonTooltip: 'Schließen',
      alertDialogLabel: 'Benachrichtigung',
      dialogLabel: 'Dialogfeld',
      bottomSheetLabel: 'Ansicht am unteren Rand',
      modalBarrierDismissLabel: 'Schließen',
      cutButtonLabel: 'Ausschneiden',
      copyButtonLabel: 'Kopieren',
      pasteButtonLabel: 'Einsetzen',
      selectAllButtonLabel: 'Alle auswählen',
    ),
    'it': SystemLabels._(
      backButtonTooltip: 'Indietro',
      closeButtonTooltip: 'Chiudi',
      alertDialogLabel: 'Avviso',
      dialogLabel: 'Finestra di dialogo',
      bottomSheetLabel: 'Riquadro inferiore',
      modalBarrierDismissLabel: 'Ignora',
      cutButtonLabel: 'Taglia',
      copyButtonLabel: 'Copia',
      pasteButtonLabel: 'Incolla',
      selectAllButtonLabel: 'Seleziona tutto',
    ),
    'hr': SystemLabels._(
      backButtonTooltip: 'Natrag',
      closeButtonTooltip: 'Zatvori',
      alertDialogLabel: 'Upozorenje',
      dialogLabel: 'Dijalog',
      bottomSheetLabel: 'Donja tablica',
      modalBarrierDismissLabel: 'Odbaci',
      cutButtonLabel: 'Izreži',
      copyButtonLabel: 'Kopiraj',
      pasteButtonLabel: 'Zalijepi',
      selectAllButtonLabel: 'Odaberi sve',
    ),
  };

  @override
  final String backButtonTooltip;

  @override
  final String closeButtonTooltip;

  @override
  final String alertDialogLabel;

  @override
  final String dialogLabel;

  @override
  final String bottomSheetLabel;

  @override
  final String modalBarrierDismissLabel;

  @override
  final String cutButtonLabel;

  @override
  final String copyButtonLabel;

  @override
  final String pasteButtonLabel;

  @override
  final String selectAllButtonLabel;

  // What is behind an open sheet. Flutter's "Scrim" says nothing to anybody.
  @override
  String get scrimLabel => modalBarrierDismissLabel;

  // The rest of the English sentence would be the only one on the page.
  @override
  String scrimOnTapHint(String modalRouteContentName) => closeButtonTooltip;
}

class _Delegate extends LocalizationsDelegate<MaterialLocalizations> {
  const _Delegate();

  @override
  bool isSupported(Locale locale) => true;

  @override
  Future<MaterialLocalizations> load(Locale locale) => SynchronousFuture(
    SystemLabels._byLanguage[locale.languageCode] ?? SystemLabels._english,
  );

  @override
  bool shouldReload(_Delegate old) => false;
}

/// Flutter complains about a language without one. The app has no such control.
class _CupertinoDelegate extends LocalizationsDelegate<CupertinoLocalizations> {
  const _CupertinoDelegate();

  @override
  bool isSupported(Locale locale) => true;

  @override
  Future<CupertinoLocalizations> load(Locale locale) =>
      SynchronousFuture(const DefaultCupertinoLocalizations());

  @override
  bool shouldReload(_CupertinoDelegate old) => false;
}
