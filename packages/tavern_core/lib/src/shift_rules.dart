import 'one_line.dart';

/// The most characters that the name of a shift can have.
const maxShiftNameLength = 40;

/// [input] as it is stored for a shift or a kind of shift, or `null` if it is
/// too long, looks blank, or has characters that could make it look like
/// another name.
String? normalizeShiftName(String input) =>
    normalizeLine(input, maxLength: maxShiftNameLength);

/// The Monday of the week that the date of [date] is in, as midnight UTC.
DateTime mondayOf(DateTime date) =>
    DateTime.utc(date.year, date.month, date.day - (date.weekday - 1));
