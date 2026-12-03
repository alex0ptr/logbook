import 'package:flutter/foundation.dart';
import 'package:logbook_core/logbook_core.dart';
import 'package:material_ui/material_ui.dart';

import 'cue_animation.dart';
import 'edit_field.dart';
import 'format.dart';
import 'theme.dart';

/// The floating bar at the bottom: what runs, for how long, and stop.
///
/// It shows the core's status as of its last build. The screen around it
/// rebuilds at each full minute and when the app is back from sleep, so the
/// elapsed time ticks; the time comes from the core's clock, never from the
/// widget.
class Player extends StatelessWidget {
  const Player({
    super.key,
    required this.logbook,
    required this.cues,
    this.noteFocus,
  });

  final Logbook logbook;

  /// What tracking just did, shown as an animation at the player.
  final ValueListenable<CueEvent?> cues;

  /// The focus node of the note field, so that the screen can put the
  /// cursor there.
  final FocusNode? noteFocus;

  @override
  Widget build(BuildContext context) {
    final status = logbook.status();
    // The animations reach out of the player, so they are drawn over it
    // without taking room.
    return Stack(
      clipBehavior: Clip.none,
      children: [
        _bar(context, status),
        Positioned(
          left: 0,
          right: 0,
          top: -30,
          child: Center(child: StartLights(events: cues)),
        ),
        // Centred on the stop button: 12 of padding and half of its 40
        // from the right, half of the bar's 72 from the top.
        Positioned(
          right: 32 - StopRings.extent / 2,
          top: 36 - StopRings.extent / 2,
          child: StopRings(events: cues),
        ),
      ],
    );
  }

  Widget _bar(BuildContext context, TimerStatus? status) {
    return Container(
      key: const Key('player'),
      height: 72,
      padding: const EdgeInsets.fromLTRB(22, 12, 12, 12),
      decoration: BoxDecoration(
        color: status == null
            ? LogbookColors.of(context).card
            : LogbookColors.of(context).ink,
        borderRadius: BorderRadius.circular(40),
        border: Border.all(color: LogbookColors.of(context).line),
        boxShadow: LogbookColors.of(context).playerShadow,
      ),
      child: status == null
          ? const _Idle()
          : _Running(status, logbook, noteFocus, cues),
    );
  }
}

class _Idle extends StatelessWidget {
  const _Idle();

  @override
  Widget build(BuildContext context) => Center(
    child: Text(
      'Nothing is running',
      style: TextStyle(color: LogbookColors.of(context).muted),
    ),
  );
}

class _Running extends StatelessWidget {
  const _Running(this.status, this.logbook, this.noteFocus, this.cues);

  final TimerStatus status;
  final Logbook logbook;
  final FocusNode? noteFocus;
  final ValueListenable<CueEvent?> cues;

  @override
  Widget build(BuildContext context) {
    final colors = LogbookColors.of(context);
    final description = status.project.description;
    return Row(
      children: [
        Expanded(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Stack(
                    clipBehavior: Clip.none,
                    alignment: Alignment.center,
                    children: [
                      _Pulse(
                        child: CircleAvatar(
                          key: const Key('player-color'),
                          radius: 5,
                          backgroundColor: Color(status.project.color),
                        ),
                      ),
                      Positioned(
                        // Centred on the dot, whose radius is 5.
                        left: 5 - SwitchRing.extent / 2,
                        top: 5 - SwitchRing.extent / 2,
                        child: SwitchRing(
                          events: cues,
                          color: Color(status.project.color),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      status.project.name,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: colors.onInk),
                    ),
                  ),
                  if (description != null) ...[
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        description,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: colors.onInk.withValues(alpha: 0.6),
                          fontSize: 12,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
              EditField(
                key: Key('player-note-${status.entry.id}'),
                focusNode: noteFocus,
                value: status.entry.note ?? '',
                hint: 'Add a note',
                maxLength: 256,
                style: TextStyle(
                  color: colors.onInk.withValues(alpha: 0.7),
                  fontSize: 12,
                ),
                onCommit: (text) =>
                    logbook.updateEntry(status.entry.id, note: text),
              ),
            ],
          ),
        ),
        const SizedBox(width: 16),
        _Clock(status, logbook),
        const SizedBox(width: 16),
        IconButton.filled(
          tooltip: 'Stop',
          onPressed: logbook.stop,
          style: IconButton.styleFrom(
            backgroundColor: colors.onInk,
            foregroundColor: colors.ink,
          ),
          icon: const Icon(Icons.stop_rounded),
        ),
      ],
    );
  }
}

/// The elapsed time over the start, which can be typed over, and a button
/// that closes the break before the running entry if there is one.
class _Clock extends StatelessWidget {
  const _Clock(this.status, this.logbook);

  final TimerStatus status;
  final Logbook logbook;

  static const _figures = [FontFeature.tabularFigures()];

  @override
  Widget build(BuildContext context) {
    final colors = LogbookColors.of(context);
    final entry = status.entry;
    final toClose = logbook.breakBeforeRunning();
    final small = TextStyle(
      color: colors.onInk.withValues(alpha: 0.5),
      fontSize: 12,
      fontFeatures: _figures,
      height: 1.2,
    );
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Text(
          formatDuration(status.elapsed),
          style: TextStyle(
            color: colors.onInk,
            fontSize: 20,
            fontWeight: FontWeight.w600,
            fontFeatures: _figures,
            height: 1,
          ),
        ),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (toClose != null) ...[
              _CloseBreakButton(
                toClose,
                onPressed: () => logbook.startNextEntryEarlier(entry.id),
              ),
              const SizedBox(width: 6),
            ],
            Text('since', style: small),
            const SizedBox(width: 4),
            EditField(
              key: Key('player-start-${entry.id}'),
              value: formatTime(entry.start),
              width: 36,
              textAlign: TextAlign.end,
              quietErrors: true,
              style: small.copyWith(
                color: colors.onInk.withValues(alpha: 0.75),
                fontWeight: FontWeight.w600,
              ),
              onCommit: (text) => logbook.updateEntry(
                entry.id,
                start: withTimeOfDay(entry.start, text),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// A small round button, as high as the start beside it, that moves the
/// start back to the end of the entry before the break.
class _CloseBreakButton extends StatelessWidget {
  const _CloseBreakButton(this.toClose, {required this.onPressed});

  final Break toClose;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final onInk = LogbookColors.of(context).onInk;
    return Tooltip(
      message:
          'Start at ${formatTime(toClose.start)}, closing the '
          '${formatLength(toClose.length)} break',
      child: InkResponse(
        key: const Key('player-close-break'),
        onTap: onPressed,
        radius: 14,
        child: Container(
          width: 16,
          height: 16,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(color: onInk.withValues(alpha: 0.35)),
          ),
          child: Icon(
            Icons.arrow_upward_rounded,
            size: 11,
            color: onInk.withValues(alpha: 0.85),
          ),
        ),
      ),
    );
  }
}

/// Fades [child] slowly in and out, to show that tracking is active without
/// drawing the eye. It stands still when the system asks to reduce motion.
class _Pulse extends StatefulWidget {
  const _Pulse({required this.child});

  final Widget child;

  @override
  State<_Pulse> createState() => _PulseState();
}

class _PulseState extends State<_Pulse> with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2400),
  );
  late final _opacity = Tween<double>(
    begin: 0.4,
    end: 1,
  ).animate(CurvedAnimation(parent: _controller, curve: Curves.easeInOut));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.stop();
      _controller.value = 1;
    } else if (!_controller.isAnimating) {
      _controller.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(
    key: const Key('player-pulse'),
    opacity: _opacity,
    child: widget.child,
  );
}
