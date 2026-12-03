import 'dart:io';

/// The environment variable that moves everything Logbook keeps on disk.
const homeVariable = 'LOGBOOK_HOME';

/// The folder that holds `config.toml`, `logs/` and, unless the
/// configuration says otherwise, the database.
///
/// It is the folder [homeVariable] names in [environment], so that a
/// development run keeps its own configuration, data and logs apart from
/// the installed app's. Without it, it is the folder [fallback] gives, the
/// application support folder.
Future<Directory> logbookHome(
  Map<String, String> environment, {
  required Future<Directory> Function() fallback,
}) async {
  final path = environment[homeVariable]?.trim();
  if (path == null || path.isEmpty) return fallback();
  return Directory(path).absolute;
}
