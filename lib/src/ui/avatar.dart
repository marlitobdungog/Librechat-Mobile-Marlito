import 'package:material_ui/material_ui.dart';

/// Initials in a coloured circle, colour picked from the name so an agent
/// always looks the same. Palette from the v1 mockups.
class InitialsAvatar extends StatelessWidget {
  const InitialsAvatar({super.key, required this.name, this.size = 40});

  final String name;
  final double size;

  static const _palette = [
    (Color(0xFFCCFBF1), Color(0xFF115E59)),
    (Color(0xFF1E3A8A), Color(0xFFFFFFFF)),
    (Color(0xFFFFEDD5), Color(0xFF9A3412)),
    (Color(0xFFE7E5E4), Color(0xFF292524)),
    (Color(0xFFEDE9FE), Color(0xFF5B21B6)),
    (Color(0xFFDCFCE7), Color(0xFF166534)),
  ];

  static String initials(String name) {
    final words = name
        .trim()
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .toList();
    if (words.isEmpty) return '?';
    if (words.length == 1) {
      return words.first
          .substring(0, words.first.length.clamp(1, 2))
          .toUpperCase();
    }
    return (words[0][0] + words[1][0]).toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    final (bg, fg) = _palette[name.hashCode.abs() % _palette.length];
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: bg, shape: BoxShape.circle),
      child: Text(
        initials(name),
        style: TextStyle(
          color: fg,
          fontWeight: FontWeight.w700,
          fontSize: size * 0.36,
        ),
      ),
    );
  }
}
