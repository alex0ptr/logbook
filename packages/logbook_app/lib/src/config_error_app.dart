import 'package:material_ui/material_ui.dart';

import 'config.dart';
import 'theme.dart';

/// Shown instead of the app when `config.toml` is invalid: what is wrong,
/// where, and that the file was left alone.
class ConfigErrorApp extends StatelessWidget {
  const ConfigErrorApp({
    super.key,
    required this.error,
    required this.configPath,
  });

  final ConfigException error;
  final String configPath;

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Logbook',
    debugShowCheckedModeBanner: false,
    theme: buildTheme(Brightness.light),
    darkTheme: buildTheme(Brightness.dark),
    home: Scaffold(
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: Builder(
              builder: (context) {
                final colors = LogbookColors.of(context);
                return Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      Icons.error_outline_rounded,
                      color: colors.bad,
                      size: 36,
                    ),
                    const SizedBox(height: 16),
                    const Text(
                      "Logbook can't start",
                      style: TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 12),
                    const Text('The configuration file is invalid:'),
                    const SizedBox(height: 8),
                    SelectableText(configPath),
                    const SizedBox(height: 16),
                    if (error.line != null)
                      Text(
                        'Line ${error.line}',
                        style: TextStyle(
                          color: colors.bad,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    SelectableText(
                      error.message,
                      style: TextStyle(color: colors.bad),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      'The file was not changed. Fix it and start Logbook '
                      'again.',
                      style: TextStyle(color: colors.muted),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    ),
  );
}
