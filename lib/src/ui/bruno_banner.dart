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

class _BrunoFloatState extends State<BrunoFloat>
    with SingleTickerProviderStateMixin {
  late final AnimationController _bob = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1600),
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
  }

  @override
  void dispose() {
    _bob.dispose();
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
            child: AnimatedSize(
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
          ),
        ),
      ),
    );
  }
}
