import 'one_line.dart';

/// The most characters that the name of a recipe can have.
const maxRecipeNameLength = 120;

/// The most characters that a recipe can use to say how much it makes.
const maxRecipeYieldLength = 60;

/// The most ingredients that a recipe can have.
const maxRecipeIngredients = 60;

/// The most characters that an ingredient can have, with its amount.
const maxRecipeIngredientLength = 120;

/// The most steps that a recipe can have.
const maxRecipeSteps = 40;

/// The most characters that a step can have.
const maxRecipeStepLength = 500;

/// [input] as it is stored as the name of a recipe, or `null` if it is too
/// long, looks blank, or has characters that could make it look like another
/// name.
String? normalizeRecipeName(String input) =>
    normalizeLine(input, maxLength: maxRecipeNameLength);

/// [input] as it is stored for how much a recipe makes, such as `4 portions`,
/// or `null` as for [normalizeRecipeName].
String? normalizeRecipeYield(String input) =>
    normalizeLine(input, maxLength: maxRecipeYieldLength);

/// [lines] as they are stored as ingredients, each with its amount, such as
/// `200 g flour`. Without blank ones. `null` if there are none, or too many, or
/// if one is not a proper line of text.
List<String>? normalizeRecipeIngredients(Iterable<String> lines) =>
    switch (_normalizeLines(
      lines,
      maxLines: maxRecipeIngredients,
      maxLength: maxRecipeIngredientLength,
    )) {
      [] => null,
      final ingredients => ingredients,
    };

/// [lines] as they are stored as steps, without blank ones, which can be none.
/// `null` if there are too many, or if one is not a proper line of text.
List<String>? normalizeRecipeSteps(Iterable<String> lines) => _normalizeLines(
  lines,
  maxLines: maxRecipeSteps,
  maxLength: maxRecipeStepLength,
);

List<String>? _normalizeLines(
  Iterable<String> lines, {
  required int maxLines,
  required int maxLength,
}) {
  final kept = <String>[];
  for (final line in lines) {
    // Text that is copied from a table has tabs.
    final text = line.replaceAll('\t', ' ').trim();
    if (text.isEmpty) {
      continue;
    }
    final normal = normalizeLine(text, maxLength: maxLength);
    if (normal == null || kept.length == maxLines) {
      return null;
    }
    kept.add(normal);
  }
  return kept;
}
