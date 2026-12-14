import 'package:flutter_svg/flutter_svg.dart';
import 'package:material_ui/material_ui.dart';

/// How Bruno poses in the chat header.
enum BrunoPose {
  idle('assets/bruno/bruno-idle.svg'),
  wave('assets/bruno/bruno-wave.svg'),
  thinking('assets/bruno/bruno-thinking.svg');

  const BrunoPose(this.asset);
  final String asset;
}

/// Whether [agentName] is Bruno. Only Bruno gets the mascot; every other
/// agent keeps its picture or initials.
bool isBruno(String agentName) => agentName.trim().toLowerCase() == 'bruno';

/// Picks Bruno's pose: thinking while the reply is being worked on, waving on
/// an empty chat, idle otherwise.
BrunoPose brunoPose({required bool working, required bool emptyChat}) {
  if (working) return BrunoPose.thinking;
  if (emptyChat) return BrunoPose.wave;
  return BrunoPose.idle;
}

/// Bruno floating over the top centre of the chat, like ChatGPT's dots.
///
/// It has no background and ignores touches, so messages show through and
/// stay tappable. It never folds away: when the keyboard is up or the screen
/// is short it just shrinks ([compact]) and turns a little see-through.
/// It bobs gently (a bit livelier while [pose] is thinking) unless the phone
/// asks for reduced motion.
class BrunoFloat extends StatefulWidget {
  const BrunoFloat({
    super.key,
    required this.pose,
    this.compact = false,
    this.fullHeight = 88,
    this.compactHeight = 56,
  });

  final BrunoPose pose;
  final bool compact;
  final double fullHeight;
  final double compactHeight;

  @override
  State<BrunoFloat> createState() => _BrunoFloatState();
}

class _BrunoFloatState extends State<BrunoFloat> with TickerProviderStateMixin {
  late final AnimationController _bob = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1600),
  );
  // Drives the thinking dots; only runs while Bruno is thinking.
  late final AnimationController _dots = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1200),
  );

  bool _reduceMotion = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = MediaQuery.disableAnimationsOf(context);
    if (_reduceMotion) {
      _bob.stop();
    } else if (!_bob.isAnimating) {
      _bob.repeat(reverse: true);
    }
    _syncDots();
  }

  @override
  void didUpdateWidget(BrunoFloat old) {
    super.didUpdateWidget(old);
    _syncDots();
  }

  bool get _showDots => widget.pose == BrunoPose.thinking;

  void _syncDots() {
    if (_showDots && !_reduceMotion) {
      if (!_dots.isAnimating) _dots.repeat();
    } else {
      _dots.stop();
    }
  }

  @override
  void dispose() {
    _bob.dispose();
    _dots.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final quick = _reduceMotion
        ? Duration.zero
        : const Duration(milliseconds: 250);
    final height = widget.compact ? widget.compactHeight : widget.fullHeight;
    final amplitude = widget.pose == BrunoPose.thinking ? 6.0 : 4.0;
    return IgnorePointer(
      child: ExcludeSemantics(
        child: AnimatedOpacity(
          duration: quick,
          opacity: widget.compact ? 0.8 : 1,
          child: AnimatedBuilder(
            animation: _bob,
            builder: (_, child) => Transform.translate(
              offset: Offset(
                0,
                -amplitude * Curves.easeInOut.transform(_bob.value),
              ),
              child: child,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                AnimatedSize(
                  duration: quick,
                  curve: Curves.easeOut,
                  child: AnimatedSwitcher(
                    duration: quick,
                    child: SvgPicture.asset(
                      widget.pose.asset,
                      key: ValueKey(widget.pose),
                      height: height,
                    ),
                  ),
                ),
                AnimatedOpacity(
                  key: const ValueKey('bruno-dots'),
                  duration: quick,
                  opacity: _showDots ? 1 : 0,
                  child: _ThinkingDots(
                    animation: _dots,
                    still: _reduceMotion,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Three dots that pulse one after another. With reduced motion they sit
/// still instead of pulsing.
class _ThinkingDots extends StatelessWidget {
  const _ThinkingDots({
    required this.animation,
    required this.still,
    required this.color,
  });

  final Animation<double> animation;
  final bool still;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 14,
      child: AnimatedBuilder(
        animation: animation,
        builder: (_, _) => Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < 3; i++)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 3),
                child: Opacity(
                  opacity: still ? 0.7 : _level(i),
                  child: Container(
                    key: ValueKey('bruno-dot-$i'),
                    width: 7,
                    height: 7,
                    decoration: BoxDecoration(
                      color: color,
                      shape: BoxShape.circle,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  // Each dot peaks a third of a cycle after the one before it.
  double _level(int i) {
    final t = (animation.value - i / 3) % 1.0;
    final wave = t < 0.5 ? t * 2 : (1 - t) * 2;
    return 0.3 + 0.7 * wave;
  }
}
