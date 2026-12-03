import 'package:flutter/services.dart';
import 'package:logbook_core/logbook_core.dart';
import 'package:material_ui/material_ui.dart';

import 'theme.dart';

/// Where the running MCP API can be reached, as the command to add it
/// needs it.
final class McpEndpoint {
  const McpEndpoint({required this.port, required this.token});

  final int port;

  /// The bearer token clients send.
  final String token;

  /// The command that adds Logbook to Claude Code for all projects of the
  /// user, not only the current one, with [token] in place, or with
  /// [shownToken] instead to put it on screen.
  String command({String? shownToken}) =>
      'claude mcp add --scope user --transport http logbook '
      'http://127.0.0.1:$port/mcp \\\n'
      '  --header "Authorization: Bearer ${shownToken ?? token}"';
}

/// Shows how to add Logbook to Claude Code: the command, ready to copy.
Future<void> showConnectClaude(
  BuildContext context, {
  required McpEndpoint endpoint,
  required LogbookLog log,
}) {
  log.debug('connect_claude_opened');
  return showDialog<void>(
    context: context,
    builder: (_) => _ConnectClaude(endpoint: endpoint, log: log),
  );
}

class _ConnectClaude extends StatefulWidget {
  const _ConnectClaude({required this.endpoint, required this.log});

  final McpEndpoint endpoint;
  final LogbookLog log;

  @override
  State<_ConnectClaude> createState() => _ConnectClaudeState();
}

class _ConnectClaudeState extends State<_ConnectClaude> {
  /// The token is hidden until asked for, so that it does not show on a
  /// shared screen. The copied command always has it.
  var _tokenShown = false;
  var _copied = false;

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: widget.endpoint.command()));
    widget.log.debug('mcp_command_copied');
    if (mounted) setState(() => _copied = true);
  }

  @override
  Widget build(BuildContext context) {
    final colors = LogbookColors.of(context);
    final endpoint = widget.endpoint;
    return Dialog(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 12, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Icon(Icons.smart_toy_outlined, size: 22),
                  const SizedBox(width: 10),
                  const Expanded(
                    child: Text(
                      'Connect Claude Code',
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close',
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close_rounded),
                    color: colors.muted,
                  ),
                ],
              ),
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      'Run this in a terminal to add Logbook as an MCP server.',
                      style: TextStyle(color: colors.muted),
                    ),
                    const SizedBox(height: 12),
                    DecoratedBox(
                      decoration: BoxDecoration(
                        color: colors.chip,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: SelectableText(
                          key: const Key('mcp-command'),
                          endpoint.command(
                            shownToken: _tokenShown
                                ? null
                                : '•' * endpoint.token.length.clamp(8, 24),
                          ),
                          style: TextStyle(
                            fontFamily: 'Menlo',
                            fontSize: 12.5,
                            height: 1.5,
                            color: colors.text,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        TextButton.icon(
                          onPressed: () =>
                              setState(() => _tokenShown = !_tokenShown),
                          icon: Icon(
                            _tokenShown
                                ? Icons.visibility_off_outlined
                                : Icons.visibility_outlined,
                            size: 18,
                          ),
                          label: Text(
                            _tokenShown ? 'Hide token' : 'Show token',
                          ),
                          style: TextButton.styleFrom(
                            foregroundColor: colors.muted,
                          ),
                        ),
                        const Spacer(),
                        OutlinedButton.icon(
                          onPressed: _copy,
                          icon: Icon(
                            _copied ? Icons.check_rounded : Icons.copy_rounded,
                            size: 16,
                          ),
                          label: Text(_copied ? 'Copied' : 'Copy command'),
                          style: pillButtonStyle(
                            context,
                            foreground: colors.text,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
