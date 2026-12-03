import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import 'sounds.dart';

/// One occurrence of a [Cue]. A new one starts its animation again, even
/// for the same cue twice in a row.
final class CueEvent {
  CueEvent(this.cue);

  /// What tracking did.
  final Cue cue;
  var _claimed = false;

  /// Whether this is the first call, so that an animation built after the
  /// event, e.g. with the player that it changes, plays it exactly once.
  bool claim() {
    if (_claimed) return false;
    _claimed = true;
    return true;
  }
}

/// Plays the animation of [cue] whenever [events] reports it, and shows
/// nothing in between. Another cue cuts it short, as its sound is cut off.
///
/// [builder] draws the animation at [progress], from 0 to 1.
class CueAnimation extends StatefulWidget {
  const CueAnimation({
    super.key,
    required this.events,
    required this.cue,
    required this.duration,
    required this.builder,
  });

  /// What tracking did last.
  final ValueListenable<CueEvent?> events;

  /// The cue this animation is for.
  final Cue cue;

  /// How long the animation runs.
  final Duration duration;
  final Widget Function(BuildContext context, double progress) builder;

  @override
  State<CueAnimation> createState() => _CueAnimationState();
}

class _CueAnimationState extends State<CueAnimation>
    with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(
    vsync: this,
    duration: widget.duration,
  )..addStatusListener((_) => setState(() {}));

  @override
  void initState() {
    super.initState();
    widget.events.addListener(_onEvent);
    _onEvent();
  }

  @override
  void didUpdateWidget(CueAnimation old) {
    super.didUpdateWidget(old);
    if (old.events != widget.events) {
      old.events.removeListener(_onEvent);
      widget.events.addListener(_onEvent);
    }
  }

  void _onEvent() {
    final event = widget.events.value;
    if (event == null) return;
    if (event.cue != widget.cue) {
      _controller.reset();
    } else if (event.claim()) {
      _controller.forward(from: 0);
    }
  }

  @override
  void dispose() {
    widget.events.removeListener(_onEvent);
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_controller.isAnimating) return const SizedBox.shrink();
    return IgnorePointer(
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, _) => widget.builder(context, _controller.value),
      ),
    );
  }
}

/// The three lights above the player while the start sound counts down:
/// red one by one, then all green, as `start.m4a` plays its tones.
class StartLights extends StatelessWidget {
  const StartLights({super.key, required this.events});

  /// What tracking did last.
  final ValueListenable<CueEvent?> events;

  static const _duration = Duration(milliseconds: 2400);

  /// When each tone of `start.m4a` sounds, in seconds; the last is "go".
  /// They are the cues `design/sounds/index.html` shows for it.
  static const _lights = [0.01, 0.41, 0.81];
  static const _go = 1.21;

  static const _off = Color(0x33888780);
  static const _red = Color(0xFFE24B4A);
  static const _green = Color(0xFF639922);

  @override
  Widget build(BuildContext context) => CueAnimation(
    events: events,
    cue: Cue.start,
    duration: _duration,
    builder: (context, progress) {
      // Seconds since the start, as the cues of the sound are given.
      final length = _duration.inMilliseconds / 1000;
      final t = progress * length;
      final opacity = t < 0.1
          ? t / 0.1
          : t > length - 0.5
          ? ((length - t) / 0.5).clamp(0.0, 1.0)
          : 1.0;
      return Opacity(
        key: const Key('cue-start'),
        opacity: opacity,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final at in _lights)
              Container(
                width: 14,
                height: 14,
                margin: const EdgeInsets.symmetric(horizontal: 5),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: t >= _go
                      ? _green
                      : t >= at
                      ? _red
                      : _off,
                ),
              ),
          ],
        ),
      );
    },
  );
}

/// A ring that leaves the project's dot when tracking switches to it.
class SwitchRing extends StatelessWidget {
  const SwitchRing({super.key, required this.events, required this.color});

  /// The width and height it paints in, centred on the dot.
  static const extent = 44.0;

  /// What tracking did last.
  final ValueListenable<CueEvent?> events;

  /// The colour of the project tracking switched to.
  final Color color;

  @override
  Widget build(BuildContext context) => CueAnimation(
    events: events,
    cue: Cue.switchEntry,
    duration: const Duration(milliseconds: 700),
    builder: (context, progress) => CustomPaint(
      key: const Key('cue-switch'),
      size: const Size.square(extent),
      painter: _RingsPainter(
        color: color,
        rings: [(grown: progress, from: 5, to: extent / 2 - 2)],
      ),
    ),
  );
}

/// Rings that spread from the stop button, calm like the resolving chord.
class StopRings extends StatelessWidget {
  const StopRings({super.key, required this.events});

  /// The width and height it paints in, centred on the stop button.
  static const extent = 150.0;

  /// What tracking did last.
  final ValueListenable<CueEvent?> events;

  static const _color = Color(0xFF1D9E75);

  /// Each ring starts this share of the animation after the one before.
  static const _stagger = 0.15;

  @override
  Widget build(BuildContext context) => CueAnimation(
    events: events,
    cue: Cue.stop,
    duration: const Duration(milliseconds: 2400),
    builder: (context, progress) => CustomPaint(
      key: const Key('cue-stop'),
      size: const Size.square(extent),
      painter: _RingsPainter(
        color: _color,
        rings: [
          for (var i = 0; i < 3; i++)
            (
              grown: ((progress - i * _stagger) / (1 - 2 * _stagger)).clamp(
                0.0,
                1.0,
              ),
              from: 20,
              to: extent / 2 - 3,
            ),
        ],
      ),
    ),
  );
}

/// One ring: how far it has grown (0 to 1) from the radius `from` to the
/// radius `to`.
typedef _Ring = ({double grown, double from, double to});

/// Rings around the centre; each fades as it grows.
class _RingsPainter extends CustomPainter {
  _RingsPainter({required this.color, required this.rings});

  final Color color;
  final List<_Ring> rings;

  @override
  void paint(Canvas canvas, Size size) {
    final centre = size.center(Offset.zero);
    for (final (:grown, :from, :to) in rings) {
      if (grown <= 0 || grown >= 1) continue;
      final eased = Curves.easeOut.transform(grown);
      canvas.drawCircle(
        centre,
        from + (to - from) * eased,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = color.withValues(alpha: 0.7 * (1 - grown)),
      );
    }
  }

  @override
  bool shouldRepaint(_RingsPainter old) => true;
}
