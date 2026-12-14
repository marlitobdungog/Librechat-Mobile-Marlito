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

/// Bruno at the top centre of the chat. Folds away ([visible] false) so it
/// never pushes messages off a small screen. Floats gently unless the phone
/// asks for reduced motion.
class BrunoBanner extends StatefulWidget {
  const BrunoBanner({
    super.key,
    required this.pose,
    this.visible = true,
    this.height = 96,
  });

  final BrunoPose pose;
  final bool visible;
  final double height;

  @override
  State<BrunoBanner> createState() => _BrunoBannerState();
}

class _BrunoBannerState extends State<BrunoBanner>
    with SingleTickerProviderStateMixin {
  late final AnimationController _float = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 3200),
  );

  bool _reduceMotion = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = MediaQuery.disableAnimationsOf(context);
    _syncFloat();
  }

  @override
  void didUpdateWidget(BrunoBanner old) {
    super.didUpdateWidget(old);
    _syncFloat();
  }

  void _syncFloat() {
    final run = widget.visible && !_reduceMotion;
    if (run && !_float.isAnimating) {
      _float.repeat(reverse: true);
    } else if (!run && _float.isAnimating) {
      _float.stop();
    }
  }

  @override
  void dispose() {
    _float.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final fade = _reduceMotion
        ? Duration.zero
        : const Duration(milliseconds: 250);
    return ExcludeSemantics(
      child: AnimatedContainer(
        duration: _reduceMotion
            ? Duration.zero
            : const Duration(milliseconds: 200),
        curve: Curves.easeOut,
        height: widget.visible ? widget.height : 0,
        clipBehavior: Clip.hardEdge,
        decoration: const BoxDecoration(),
        alignment: Alignment.center,
        child: AnimatedBuilder(
          animation: _float,
          builder: (_, child) => Transform.translate(
            offset: Offset(0, -3 * Curves.easeInOut.transform(_float.value)),
            child: child,
          ),
          child: AnimatedSwitcher(
            duration: fade,
            child: SvgPicture.asset(
              widget.pose.asset,
              key: ValueKey(widget.pose),
              height: widget.height - 8,
            ),
          ),
        ),
      ),
    );
  }
}
