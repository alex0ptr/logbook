import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

import 'src/app.dart';
import 'src/bootstrap.dart';
import 'src/config.dart';
import 'src/config_error_app.dart';
import 'src/connect_claude.dart';
import 'src/home.dart';
import 'src/sounds.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // LOGBOOK_HOME moves the configuration, the logs and the database, e.g. to
  // keep a development run apart from the installed app.
  final support = await logbookHome(
    Platform.environment,
    fallback: getApplicationSupportDirectory,
  );
  try {
    final app = bootstrap(support, environment: Platform.environment);
    await app.startApi();
    final sounds = AudioSoundPlayer(log: app.logger);
    runApp(
      LogbookApp(
        logbook: app.logbook,
        sounds: sounds,
        log: app.logger,
        mcp: app.server == null
            ? null
            : McpEndpoint(
                port: app.config.apiPort,
                token: app.config.apiToken!,
              ),
      ),
    );
    // After the window is up, so that a sound that is slow to load never
    // holds the app back; one played before it is ready is left out.
    unawaited(sounds.load());
  } on ConfigException catch (error) {
    // There is no logger yet, as it needs the configuration, so the reason
    // goes to the terminal as well as to the error screen.
    stderr.writeln('Logbook cannot start: $error');
    runApp(
      ConfigErrorApp(
        error: error,
        configPath: '${support.path}/$configFileName',
      ),
    );
  }
}
