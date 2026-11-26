import 'package:material_ui/material_ui.dart';

/// Look of the public website: warm paper background, deep ink, JMR red accents, DM Sans.
class Site {
  Site._();

  static const String font = 'DMSans';

  // Surfaces
  static const Color paper = Color(0xFFF8F6F2);
  static const Color band = Color(0xFFF0ECE6);
  static const Color heroTop = Color(0xFFF5F1EB);
  static const Color heroBottom = Color(0xFFEBDDD0);
  static const Color line = Color(0xFFE5E0D8);
  static const Color card = Colors.white;

  // Text
  static const Color ink = Color(0xFF242A2D);
  static const Color body = Color(0xFF666B6E);
  static const Color soft = Color(0xFF9A9C9B);

  // JMR red
  static const Color red = Color(0xFFC8372D); // headline accent, eyebrows, active underline
  static const Color redDeep = Color(0xFF8F1F18); // buttons
  static const Color redDeeper = Color(0xFF741812); // button hover
  static const Color rose = Color(0xFFF4DCD7);

  // Illustration
  static const Color sun = Color(0xFFF3CFBF);
  static const Color peach = Color(0xFFEBC8B3);
  static const Color ridgeFar = Color(0xFFD9CFC5);
  static const Color ridgeMid = Color(0xFFC8BBAF);
  static const Color hill = Color(0xFFB58A82);
  static const Color hillDeep = Color(0xFF7A3832);
  static const Color road = Color(0xFF3A3436);
  static const Color good = Color(0xFF3F7D5C);

  static const double maxWidth = 1340;
  static const double heroWidth = 1440;

  static bool wide(BuildContext context) => MediaQuery.sizeOf(context).width >= 900;

  static TextStyle text(double size, {FontWeight weight = FontWeight.w400, Color color = body, double? height, double spacing = 0}) =>
      TextStyle(fontFamily: font, fontSize: size, fontWeight: weight, color: color, height: height, letterSpacing: spacing);

  /// Big two-tone headline: [first] in ink, [second] in red.
  static Widget headline(String first, String second, {required double size, TextAlign align = TextAlign.start}) {
    final TextStyle base = text(size, weight: FontWeight.w500, color: ink, height: 1.04, spacing: -size * 0.045);
    return Text.rich(
      TextSpan(
        children: <InlineSpan>[
          TextSpan(text: '$first\n', style: base),
          TextSpan(
            text: second,
            style: base.copyWith(color: red),
          ),
        ],
      ),
      textAlign: align,
    );
  }
}

/// Centres content at the site's max width with side padding.
class SiteFrame extends StatelessWidget {
  const SiteFrame({super.key, required this.child, this.vertical = 0, this.maxWidth = Site.maxWidth});
  final Widget child;
  final double vertical;
  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    final double side = Site.wide(context) ? 48 : 20;
    return Center(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: side, vertical: vertical),
          child: child,
        ),
      ),
    );
  }
}

/// Small uppercase label above headlines, optionally with a red dot.
class Eyebrow extends StatelessWidget {
  const Eyebrow(this.label, {super.key, this.dot = false, this.color = Site.red});
  final String label;
  final bool dot;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        if (dot) ...<Widget>[
          Container(
            width: 14,
            height: 14,
            decoration: BoxDecoration(shape: BoxShape.circle, color: color.withValues(alpha: 0.16)),
            alignment: Alignment.center,
            child: Container(
              width: 7,
              height: 7,
              decoration: BoxDecoration(shape: BoxShape.circle, color: color),
            ),
          ),
          const SizedBox(width: 10),
        ],
        Flexible(
          child: Text(
            label.toUpperCase(),
            style: Site.text(11.5, weight: FontWeight.w600, color: color, spacing: 2.2),
          ),
        ),
      ],
    );
  }
}

/// Solid deep-red button with an arrow.
class SiteButton extends StatelessWidget {
  const SiteButton(this.label, {super.key, required this.onPressed, this.arrow = true, this.compact = false});
  final String label;
  final VoidCallback onPressed;
  final bool arrow;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    return FilledButton(
      onPressed: onPressed,
      style: ButtonStyle(
        backgroundColor: WidgetStateProperty.resolveWith((Set<WidgetState> s) => s.contains(WidgetState.hovered) ? Site.redDeeper : Site.redDeep),
        foregroundColor: const WidgetStatePropertyAll<Color>(Colors.white),
        padding: WidgetStatePropertyAll<EdgeInsets>(EdgeInsets.symmetric(horizontal: compact ? 20 : 24, vertical: compact ? 16 : 20)),
        shape: WidgetStatePropertyAll<OutlinedBorder>(RoundedRectangleBorder(borderRadius: BorderRadius.circular(4))),
        elevation: const WidgetStatePropertyAll<double>(0),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Text(
            label,
            style: Site.text(compact ? 14 : 15, weight: FontWeight.w600, color: Colors.white),
          ),
          if (arrow) ...<Widget>[const SizedBox(width: 12), const Icon(Icons.arrow_forward, size: 18)],
        ],
      ),
    );
  }
}

/// Text link with an arrow ("Explore our services ↗", "Discover the service ↗", "View all services →").
class ArrowLink extends StatefulWidget {
  const ArrowLink(this.label, {super.key, required this.onTap, this.diagonal = true, this.underline = false, this.color = Site.ink});
  final String label;
  final VoidCallback onTap;
  final bool diagonal;
  final bool underline;
  final Color color;

  @override
  State<ArrowLink> createState() => _ArrowLinkState();
}

class _ArrowLinkState extends State<ArrowLink> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final Color color = _hover ? Site.red : widget.color;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: Container(
          padding: EdgeInsets.only(bottom: widget.underline ? 8 : 0),
          decoration: widget.underline
              ? BoxDecoration(
                  border: Border(bottom: BorderSide(color: color.withValues(alpha: 0.5), width: 1.4)),
                )
              : null,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text(
                widget.label,
                style: Site.text(14, weight: FontWeight.w600, color: color),
              ),
              const SizedBox(width: 10),
              AnimatedSlide(
                offset: _hover ? (widget.diagonal ? const Offset(0.15, -0.15) : const Offset(0.2, 0)) : Offset.zero,
                duration: const Duration(milliseconds: 160),
                child: Icon(widget.diagonal ? Icons.north_east : Icons.arrow_forward, size: 17, color: color),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// White card with the site's hairline border.
class SiteCard extends StatelessWidget {
  const SiteCard({super.key, required this.child, this.padding = EdgeInsets.zero});
  final Widget child;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: Site.card,
        border: Border.all(color: Site.line),
      ),
      child: child,
    );
  }
}

/// Small numbered tag ("01") used on illustration cards.
class NumberTag extends StatelessWidget {
  const NumberTag(this.number, {super.key});
  final int number;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
      decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.85), borderRadius: BorderRadius.circular(2)),
      child: Text(
        number.toString().padLeft(2, '0'),
        style: Site.text(11, weight: FontWeight.w600, color: Site.red, spacing: 1.2),
      ),
    );
  }
}
