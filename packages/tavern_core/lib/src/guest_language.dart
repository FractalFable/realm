/// The languages of the guest app, in the order in which it offers them.
///
/// A text that a venue has not translated shows in another language, see
/// `LocalizedText.resolve`.
enum GuestLanguage {
  en('English'),
  sl('Slovenščina'),
  de('Deutsch'),
  it('Italiano'),
  hr('Hrvatski');

  const GuestLanguage(this.ownName);

  /// What the language calls itself.
  final String ownName;
}
