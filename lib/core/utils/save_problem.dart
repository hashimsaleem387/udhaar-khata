import 'package:sqflite/sqflite.dart';

/// Is the phone's storage full? (SQLite's own code 13, or Android's
/// "no space left" when writing a file.)
bool isStorageFull(Object error) {
  if (error is DatabaseException && (error.getResultCode() ?? 0) & 0xff == 13) {
    return true;
  }
  final String text = '$error'.toLowerCase();
  return text.contains('disk is full') ||
      text.contains('sqlite_full') ||
      text.contains('no space left') ||
      text.contains('enospc');
}

/// What to tell the person when something could not be saved. Shown with
/// the form still open, so nothing typed is lost.
String saveProblem(
  Object error, [
  String otherwise = 'Could not save. Please try again.',
]) => isStorageFull(error)
    ? 'The phone\'s storage is full. Delete some photos or videos, then try '
          'again.'
    : otherwise;
