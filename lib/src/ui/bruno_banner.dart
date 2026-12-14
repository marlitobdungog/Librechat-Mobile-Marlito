import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter_svg/flutter_svg.dart';
import 'package:material_ui/material_ui.dart';

/// How Bruno poses in the chat.
enum BrunoPose { idle, wave, thinking }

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

/// Where each moving part of Bruno sits in one pose. Angles are degrees.
class BrunoLook {
  const BrunoLook({
    this.tilt = 0,
    this.upper = 0,
    this.fore = 0,
    this.eyeDx = 0,
    this.eyeDy = 0,
    this.happy = 0,
    this.wave = 0,
  });

  /// Whole body lean.
  final double tilt;

  /// Right upper arm turn about the shoulder, and forearm turn about the elbow.
  final double upper;
  final double fore;

  /// Where the eyes look.
  final double eyeDx;
  final double eyeDy;

  /// 0 = round eyes, 1 = happy arcs.
  final double happy;

  /// 0..1: how much the forearm swings back and forth.
  final double wave;

  static const idle = BrunoLook();
  static const waving = BrunoLook(
    tilt: -3,
    upper: -103.1,
    fore: -44.9,
    happy: 1,
    wave: 1,
  );
  static const thinking = BrunoLook(
    tilt: -6,
    upper: -63,
    fore: -125,
    eyeDx: 5,
    eyeDy: -5,
  );

  static BrunoLook of(BrunoPose p) => switch (p) {
    BrunoPose.idle => idle,
    BrunoPose.wave => waving,
    BrunoPose.thinking => thinking,
  };

  static BrunoLook lerp(BrunoLook a, BrunoLook b, double t) => BrunoLook(
    tilt: ui.lerpDouble(a.tilt, b.tilt, t)!,
    upper: ui.lerpDouble(a.upper, b.upper, t)!,
    fore: ui.lerpDouble(a.fore, b.fore, t)!,
    eyeDx: ui.lerpDouble(a.eyeDx, b.eyeDx, t)!,
    eyeDy: ui.lerpDouble(a.eyeDy, b.eyeDy, t)!,
    happy: ui.lerpDouble(a.happy, b.happy, t)!,
    wave: ui.lerpDouble(a.wave, b.wave, t)!,
  );
}

/// Bruno, drawn from separate pieces (body, head, eyes, mouth, arms) so the
/// parts can move on their own. Every piece is an SVG with the same
/// 300x380 canvas, so they stack without any offsets.
///
/// [blink] 0..1 closes the eyes, [nod] 0..1 dips the head and smiles.
class BrunoFigure extends StatelessWidget {
  const BrunoFigure({
    super.key,
    required this.height,
    this.look = BrunoLook.idle,
    this.blink = 0,
    this.nod = 0,
    this.wiggle = 0,
  });

  final double height;
  final BrunoLook look;
  final double blink;
  final double nod;

  /// -1..1 forearm swing while waving.
  final double wiggle;

  static const _w = 300.0;
  static const _h = 380.0;
  // Offsets are measured from the centre of the 300x380 canvas.
  static const _neck = Offset(0, -30);
  static const _shoulder = Offset(50, 6);
  static const _elbow = Offset(57.1, 39.3);
  static const _eyes = Offset(0, -92);

  static const _dir = 'assets/bruno/layers/';
  static Widget _layer(String name) =>
      SvgPicture.asset('$_dir$name.svg', width: _w, height: _h);

  static double _rad(double deg) => deg * math.pi / 180;

  @override
  Widget build(BuildContext context) {
    final happy = math.max(look.happy, math.sin(math.pi * nod)).clamp(0.0, 1.0);
    final dip = 7 * math.sin(math.pi * nod);
    final fore = look.fore + wiggle * look.wave * 18;
    return SizedBox(
      height: height,
      width: height * _w / _h,
      child: FittedBox(
        child: SizedBox(
          width: _w,
          height: _h,
          child: Transform.rotate(
            angle: _rad(look.tilt),
            origin: _neck,
            child: Stack(
              children: [
                _layer('body'),
                Transform.translate(
                  offset: Offset(0, dip),
                  child: Stack(
                    children: [
                      _layer('head'),
                      Transform.translate(
                        offset: Offset(look.eyeDx, look.eyeDy),
                        child: Transform(
                          transform: Matrix4.diagonal3Values(
                            1,
                            1 - 0.92 * blink,
                            1,
                          ),
                          origin: _eyes,
                          child: Stack(
                            children: [
                              Opacity(
                                key: const ValueKey('bruno-eyes-open'),
                                opacity: 1 - happy,
                                child: _layer('eyes_open'),
                              ),
                              Opacity(
                                key: const ValueKey('bruno-eyes-happy'),
                                opacity: happy,
                                child: _layer('eyes_happy'),
                              ),
                            ],
                          ),
                        ),
                      ),
                      _layer('mouth'),
                      _layer('neck'),
                    ],
                  ),
                ),
                _layer('arm_left'),
                Transform.rotate(
                  angle: _rad(look.upper),
                  origin: _shoulder,
                  child: Stack(
                    children: [
                      _layer('arm_right_upper'),
                      Transform.rotate(
                        angle: _rad(fore),
                        origin: _elbow,
                        child: _layer('arm_right_fore'),
                      ),
                      _layer('arm_right_cap'),
                    ],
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

/// Bruno floating over the top centre of the chat, like ChatGPT's dots.
///
/// It has no background and ignores touches, so messages show through and
/// stay tappable. It never folds away: when the keyboard is up or the screen
/// is short it just shrinks ([compact]) and turns a little see-through.
/// Bruno bobs, blinks now and then, glides between poses, waves on an empty
/// chat, shows thinking dots while [pose] is thinking and nods when a reply
/// finishes. With reduced motion he holds still and poses simply switch.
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
  // 0 -> 1 glide from the previous pose to the current one.
  late final AnimationController _glide = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 450),
    value: 1,
  );
  late final AnimationController _wave = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 380),
  );
  // One slow cycle; the blink is a short stretch at the end of it.
  late final AnimationController _blink = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 4200),
  );
  late final AnimationController _nod = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 800),
  );

  late BrunoLook _from = BrunoLook.of(widget.pose);
  late BrunoLook _to = _from;
  bool _reduceMotion = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = MediaQuery.disableAnimationsOf(context);
    if (_reduceMotion) {
      _bob.stop();
      _blink.stop();
      _nod.value = 0;
      _glide.value = 1;
      _from = _to;
    } else {
      if (!_bob.isAnimating) _bob.repeat(reverse: true);
      if (!_blink.isAnimating) _blink.repeat();
    }
    _sync();
  }

  @override
  void didUpdateWidget(BrunoFloat old) {
    super.didUpdateWidget(old);
    if (old.pose != widget.pose) {
      final now = _look;
      _from = now;
      _to = BrunoLook.of(widget.pose);
      if (_reduceMotion) {
        _from = _to;
        _glide.value = 1;
      } else {
        _glide.forward(from: 0);
        if (old.pose == BrunoPose.thinking) _nod.forward(from: 0);
      }
    }
    _sync();
  }

  BrunoLook get _look =>
      BrunoLook.lerp(_from, _to, Curves.easeInOut.transform(_glide.value));

  bool get _showDots => widget.pose == BrunoPose.thinking;

  void _sync() {
    if (_showDots && !_reduceMotion) {
      if (!_dots.isAnimating) _dots.repeat();
    } else {
      _dots.stop();
    }
    if (widget.pose == BrunoPose.wave && !_reduceMotion) {
      if (!_wave.isAnimating) _wave.repeat(reverse: true);
    } else {
      _wave.stop();
    }
  }

  @override
  void dispose() {
    _bob.dispose();
    _dots.dispose();
    _glide.dispose();
    _wave.dispose();
    _blink.dispose();
    _nod.dispose();
    super.dispose();
  }

  // Eyes close for a moment near the end of each blink cycle.
  double get _blinkAmount {
    final t = _blink.value;
    if (t < 0.94) return 0;
    return 1 - ((t - 0.97).abs() / 0.03);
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
                  child: AnimatedBuilder(
                    animation: Listenable.merge([_glide, _wave, _blink, _nod]),
                    builder: (_, _) => BrunoFigure(
                      height: height,
                      look: _look,
                      blink: _blinkAmount,
                      nod: _nod.value,
                      wiggle: (_wave.value - 0.5) * 2,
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
