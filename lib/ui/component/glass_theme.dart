import 'dart:ui';

import 'package:flutter/material.dart';

/// "Liquid glass" theme: frosted, translucent surfaces with a bright rim, a specular
/// highlight and a soft lift shadow. Opt-in through the Glass switch in the theme settings.
///
/// Recipe per button (see https://liquidglassdesign.com/blog/liquid-glass-button):
///   fill (white, low alpha) + backdrop blur(12) + rim (bright on top, faint at the bottom)
///   + specular sheen + shadow; primary actions get a tint; press scales to 0.97.
///
/// Flutter has no inset shadows, so the rim is a gradient stroke and the highlight is a
/// gradient overlay. The blur is a real [BackdropFilter]; it frosts what is behind the
/// button, which is why [GlassBackdrop] paints a soft colourful backdrop under the app.
class GlassTheme {
  GlassTheme._();

  static const Duration _anim = Duration(milliseconds: 160);

  /// Applies the glass look on top of an already built theme.
  static ThemeData apply(ThemeData base, {required bool dark}) {
    final scheme = base.colorScheme;
    final label = dark ? Colors.white : const Color(0xFF14161A);

    ButtonStyle glassButton({required bool primary, bool bare = false, bool circle = false}) {
      return ButtonStyle(
        elevation: const WidgetStatePropertyAll(0),
        shadowColor: const WidgetStatePropertyAll(Colors.transparent),
        surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
        backgroundColor: const WidgetStatePropertyAll(Colors.transparent),
        side: const WidgetStatePropertyAll(BorderSide.none),
        overlayColor: WidgetStatePropertyAll(Colors.white.withValues(alpha: 0.12)),
        shape: WidgetStatePropertyAll(circle ? const CircleBorder() : const StadiumBorder()),
        foregroundColor: WidgetStateProperty.resolveWith((states) {
          final color = primary ? Colors.white : (bare ? scheme.primary : label);
          return states.contains(WidgetState.disabled) ? color.withValues(alpha: 0.55) : color;
        }),
        iconColor: WidgetStateProperty.resolveWith((states) {
          final color = primary ? Colors.white : (bare ? scheme.primary : label);
          return states.contains(WidgetState.disabled) ? color.withValues(alpha: 0.55) : color;
        }),
        backgroundBuilder: (context, states, child) => GlassSurface(
          dark: dark,
          radius: 999,
          tint: primary ? scheme.primary : null,
          bare: bare,
          pressed: states.contains(WidgetState.pressed),
          hovered: states.contains(WidgetState.hovered) || states.contains(WidgetState.focused),
          enabled: !states.contains(WidgetState.disabled),
          child: child,
        ),
      );
    }

    final glassCard = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(18),
      side: BorderSide(color: Colors.white.withValues(alpha: dark ? 0.22 : 0.65)),
    );
    final panel = dark ? const Color(0xFF1E2230).withValues(alpha: 0.72) : Colors.white.withValues(alpha: 0.72);

    final tint = dark ? const Color(0xFF1E2230) : Colors.white;
    final glassScheme = scheme.copyWith(
      surface: tint.withValues(alpha: dark ? 0.45 : 0.55),
      surfaceContainerLowest: Colors.transparent,
      surfaceContainerLow: Colors.transparent,
      surfaceContainer: tint.withValues(alpha: dark ? 0.45 : 0.55),
      surfaceContainerHigh: tint.withValues(alpha: dark ? 0.55 : 0.65),
      surfaceContainerHighest: tint.withValues(alpha: dark ? 0.6 : 0.7),
    );

    return base.copyWith(
      colorScheme: glassScheme,
      extensions: [...base.extensions.values, GlassExtension(dark: dark)],
      scaffoldBackgroundColor: Colors.transparent,
      canvasColor: Colors.transparent,
      elevatedButtonTheme: ElevatedButtonThemeData(style: glassButton(primary: false)),
      filledButtonTheme: FilledButtonThemeData(style: glassButton(primary: true)),
      outlinedButtonTheme: OutlinedButtonThemeData(style: glassButton(primary: false)),
      textButtonTheme: TextButtonThemeData(style: glassButton(primary: false, bare: true)),
      iconButtonTheme: IconButtonThemeData(style: glassButton(primary: false, bare: true, circle: true)),
      appBarTheme: base.appBarTheme.copyWith(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
      ),
      cardTheme: base.cardTheme.copyWith(
        color: panel,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shape: glassCard,
      ),
      dialogTheme: base.dialogTheme.copyWith(
        backgroundColor: panel,
        surfaceTintColor: Colors.transparent,
        shape: glassCard,
      ),
      popupMenuTheme: base.popupMenuTheme.copyWith(
        color: panel,
        surfaceTintColor: Colors.transparent,
        shape: glassCard,
      ),
      bottomSheetTheme: base.bottomSheetTheme.copyWith(
        backgroundColor: panel,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          side: BorderSide(color: Colors.white.withValues(alpha: dark ? 0.22 : 0.65)),
        ),
      ),
      navigationBarTheme: base.navigationBarTheme.copyWith(
        backgroundColor: panel,
        surfaceTintColor: Colors.transparent,
        indicatorColor: scheme.primary.withValues(alpha: 0.28),
      ),
      switchTheme: base.switchTheme.copyWith(
        thumbColor: WidgetStateProperty.resolveWith((states) =>
            Colors.white.withValues(alpha: states.contains(WidgetState.selected) ? 0.85 : 0.6)),
        trackColor: WidgetStateProperty.resolveWith((states) => states.contains(WidgetState.selected)
            ? scheme.primary.withValues(alpha: 0.65)
            : (dark ? Colors.black.withValues(alpha: 0.35) : Colors.black.withValues(alpha: 0.12))),
        trackOutlineColor: WidgetStatePropertyAll(Colors.white.withValues(alpha: dark ? 0.35 : 0.8)),
        trackOutlineWidth: const WidgetStatePropertyAll(1.2),
      ),
      inputDecorationTheme: base.inputDecorationTheme.copyWith(
        filled: true,
        fillColor: Colors.white.withValues(alpha: dark ? 0.08 : 0.45),
      ),
    );
  }
}

/// Marker added to the theme while Glass is on; lets plain widgets switch to [GlassPanel].
class GlassExtension extends ThemeExtension<GlassExtension> {
  final bool dark;

  const GlassExtension({required this.dark});

  @override
  GlassExtension copyWith({bool? dark}) => GlassExtension(dark: dark ?? this.dark);

  @override
  GlassExtension lerp(ThemeExtension<GlassExtension>? other, double t) => t < 0.5 ? this : (other as GlassExtension? ?? this);
}

/// A rounded frosted panel (cards, grouped lists). Falls back to [fallback] when Glass is off.
class GlassPanel extends StatelessWidget {
  final Widget child;
  final double radius;
  final EdgeInsetsGeometry? padding;
  final Widget Function(Widget child) fallback;

  const GlassPanel({super.key, required this.child, required this.fallback, this.radius = 18, this.padding});

  @override
  Widget build(BuildContext context) {
    final glass = Theme.of(context).extension<GlassExtension>();
    if (glass == null) return fallback(child);
    return GlassSurface(
      dark: glass.dark,
      radius: radius,
      blur: 14,
      child: Material(
          type: MaterialType.transparency,
          child: padding == null ? child : Padding(padding: padding!, child: child)),
    );
  }
}

/// A frosted glass surface. Used as the background of every themed button.
class GlassSurface extends StatelessWidget {
  final Widget? child;
  final bool dark;
  final double radius;
  final double blur;

  /// Primary actions only: the glass is tinted with this colour.
  final Color? tint;

  /// No fill until hovered or pressed (text / icon buttons).
  final bool bare;
  final bool pressed;
  final bool hovered;
  final bool enabled;

  const GlassSurface({
    super.key,
    this.child,
    required this.dark,
    this.radius = 999,
    this.blur = 12,
    this.tint,
    this.bare = false,
    this.pressed = false,
    this.hovered = false,
    this.enabled = true,
  });

  @override
  Widget build(BuildContext context) {
    final glassWhite = dark ? 0.12 : 0.40;
    double alpha;
    if (!enabled) {
      alpha = 0.08;
    } else if (tint != null) {
      alpha = pressed ? 0.78 : (hovered ? 0.72 : 0.62);
    } else if (bare) {
      alpha = pressed ? glassWhite + 0.12 : (hovered ? glassWhite : (dark ? 0.07 : 0.22));
    } else {
      alpha = pressed ? glassWhite + 0.14 : (hovered ? glassWhite + 0.12 : glassWhite);
    }
    final fill = (tint ?? Colors.white).withValues(alpha: alpha);
    const showGlass = true;
    final border = BorderRadius.circular(radius);

    return RepaintBoundary(
        child: AnimatedScale(
      scale: pressed && enabled ? 0.97 : 1.0,
      duration: _anim(),
      curve: Curves.easeOut,
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: border,
          boxShadow: showGlass && enabled
              ? [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: pressed ? 0.20 : (dark ? 0.35 : 0.14)),
                    blurRadius: pressed ? 8 : 20,
                    offset: Offset(0, pressed ? 2 : 6),
                  ),
                ]
              : const [],
        ),
        child: ClipRRect(
          borderRadius: border,
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: bare ? blur * 0.6 : blur, sigmaY: bare ? blur * 0.6 : blur),
            child: AnimatedContainer(
              duration: _anim(),
              decoration: BoxDecoration(
                color: fill,
                // Specular highlight: bright at the top edge, fading out by mid height.
                gradient: showGlass
                    ? LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Colors.white.withValues(alpha: dark ? 0.16 : 0.45),
                          Colors.white.withValues(alpha: 0.0),
                        ],
                        stops: const [0.0, 0.55],
                      )
                    : null,
              ),
              foregroundDecoration: showGlass ? _RimDecoration(radius: radius, dark: dark) : null,
              child: child,
            ),
          ),
        ),
      ),
    ));
  }

  static Duration _anim() => GlassTheme._anim;
}

/// 1px rim: bright at the top, faint at the bottom (stands in for the inset highlights).
class _RimDecoration extends Decoration {
  final double radius;
  final bool dark;

  const _RimDecoration({required this.radius, required this.dark});

  @override
  BoxPainter createBoxPainter([VoidCallback? onChanged]) => _RimPainter(radius, dark);
}

class _RimPainter extends BoxPainter {
  final double radius;
  final bool dark;

  _RimPainter(this.radius, this.dark);

  @override
  void paint(Canvas canvas, Offset offset, ImageConfiguration configuration) {
    final size = configuration.size;
    if (size == null || size.isEmpty) return;
    final full = offset & size;
    final r = Radius.circular(radius.clamp(0, full.shortestSide / 2));
    final rect = full.deflate(0.75);
    final rrect = RRect.fromRectAndRadius(rect, r);

    // Soft inner glow hugging the edge: the thick bright lip of a lens.
    canvas.save();
    canvas.clipRRect(RRect.fromRectAndRadius(full, r));
    canvas.drawRRect(
      rrect,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 5
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3)
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.white.withValues(alpha: dark ? 0.35 : 0.8),
            Colors.white.withValues(alpha: dark ? 0.06 : 0.2),
            Colors.white.withValues(alpha: dark ? 0.18 : 0.45),
          ],
        ).createShader(rect),
    );
    canvas.restore();

    // Crisp rim: white with a faint spectral (chromatic dispersion) shimmer on the corners.
    double a(double v) => dark ? v : (v + 0.25).clamp(0.0, 1.0);
    canvas.drawRRect(
      rrect,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..shader = SweepGradient(
          startAngle: 0,
          endAngle: 6.2832,
          colors: [
            Colors.white.withValues(alpha: a(0.45)),
            const Color(0xFF7FE9FF).withValues(alpha: a(0.55)), // cyan fringe
            Colors.white.withValues(alpha: a(0.75)),
            const Color(0xFFFF8AD8).withValues(alpha: a(0.55)), // magenta fringe
            const Color(0xFFFFD27A).withValues(alpha: a(0.5)), // amber fringe
            Colors.white.withValues(alpha: a(0.45)),
          ],
          stops: const [0.0, 0.22, 0.5, 0.68, 0.82, 1.0],
        ).createShader(rect),
    );
  }
}

/// Soft colourful backdrop for the whole app, so the glass has something to frost.
class GlassBackdrop extends StatelessWidget {
  final Widget? child;
  final bool dark;
  final bool amoled;
  final Color accent;

  const GlassBackdrop({super.key, this.child, required this.dark, required this.amoled, required this.accent});

  @override
  Widget build(BuildContext context) {
    final base = amoled ? Colors.black : (dark ? const Color(0xFF0F1220) : const Color(0xFFEAF0FF));
    Widget blob(Alignment at, Color color, double radius) => Positioned.fill(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: RadialGradient(
                center: at,
                radius: radius,
                colors: [color.withValues(alpha: dark ? 0.45 : 0.55), color.withValues(alpha: 0.0)],
              ),
            ),
          ),
        );

    return ColoredBox(
      color: base,
      child: Stack(
        fit: StackFit.expand,
        children: [
          blob(const Alignment(-0.9, -0.8), accent, 0.9),
          blob(const Alignment(1.0, -0.2), const Color(0xFFB46CFF), 0.8),
          blob(const Alignment(-0.3, 1.0), const Color(0xFF2EE6C5), 0.9),
          if (child != null) child!,
        ],
      ),
    );
  }
}
