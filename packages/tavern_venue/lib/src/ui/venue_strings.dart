/// This package's texts. They move to `realm_l10n` once that package exists.
enum VenueStrings {
  en(
    loading: 'Loading',
    failed: 'We could not reach the server.',
    retry: 'Try again',
  ),
  sl(
    loading: 'Nalaganje',
    failed: 'Strežnik ni dosegljiv.',
    retry: 'Poskusi znova',
  );

  const VenueStrings({
    required this.loading,
    required this.failed,
    required this.retry,
  });

  /// Read aloud while the app starts.
  final String loading;

  /// Shown when the app cannot start.
  final String failed;

  /// Label of the retry button.
  final String retry;

  /// The texts for a [languageCode], or English.
  static VenueStrings fromCode(String languageCode) =>
      values.asNameMap()[languageCode] ?? en;
}
