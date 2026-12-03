import 'dart:io';

import 'package:logbook_core/logbook_core.dart';
import 'package:logbook_rpc/logbook_rpc.dart';
import 'package:logbook_sqlite/logbook_sqlite.dart';

import 'config.dart';
import 'logging.dart';

/// Everything the app is made of once it has started.
final class Bootstrapped {
  Bootstrapped({
    required this.config,
    required this.logger,
    required this.store,
    required this.logbook,
  });

  final AppConfig config;
  final Logger logger;
  final SqliteStore store;
  final Logbook logbook;

  /// The running API server; null while it is off or could not start.
  RpcServer? server;

  /// Starts the API on the configured port if the configuration enables
  /// it. A port that cannot be used is logged and the app goes on without
  /// the API.
  Future<void> startApi() async {
    if (!config.apiEnabled) return;
    try {
      server = await RpcServer.start(
        logbook: logbook,
        token: config.apiToken!,
        port: config.apiPort,
        log: logger,
      );
    } on SocketException {
      logger.error('api_failed', {'port': config.apiPort, 'reason': 'bind'});
    }
  }

  Future<void> close() async {
    logger.info('stopping');
    await server?.close();
    await logbook.dispose();
    store.close();
  }
}

/// Starts the app on the files in [supportDir]: reads `config.toml`, opens
/// the log in `logs/` and the database, which it brings to the latest
/// schema, and builds the [Logbook] on them. Startup and each migration are
/// logged.
///
/// Throws a [ConfigException] if the configuration is invalid; nothing is
/// opened or written then.
Bootstrapped bootstrap(
  Directory supportDir, {
  Map<String, String> environment = const {},
}) {
  // Without a configuration file this is the first start, which creates it.
  final firstStart = !File('${supportDir.path}/$configFileName').existsSync();
  final config = loadConfig(supportDir, environment: environment);
  final logger = Logger(
    level: parseLogLevel(config.logLevel),
    sink: RotatingFileSink(Directory('${supportDir.path}/logs')),
  );
  if (firstStart) logger.info('config_created');
  logger.info('starting', {
    'home': supportDir.path,
    'database': config.databasePath,
    'api': config.apiEnabled,
    'port': config.apiPort,
    'log_level': config.logLevel,
  });
  final store = SqliteStore.open(config.databasePath, log: logger);
  final logbook = Logbook(
    store: store,
    clock: const SystemClock(),
    log: logger,
  );
  logger.info('started', {'schema': store.schemaVersion});
  return Bootstrapped(
    config: config,
    logger: logger,
    store: store,
    logbook: logbook,
  );
}
