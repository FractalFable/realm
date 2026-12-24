/// The most options that one group can have, such as the kinds of milk.
const maxOptionsPerGroup = 30;

/// The most groups that one item can have.
const maxOptionGroupsPerItem = 10;

/// Whether guests can pick at least [min] and at most [max] of [options] that a
/// group has.
bool isChoiceRange({
  required int min,
  required int max,
  required int options,
}) =>
    0 <= min &&
    min <= max &&
    1 <= max &&
    max <= options &&
    options <= maxOptionsPerGroup;
