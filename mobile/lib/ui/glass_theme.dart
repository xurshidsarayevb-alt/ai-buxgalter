import 'package:flutter/material.dart';

/// Yumshoq pastel gradient va yarim shaffof (frosted) glassmorphism dizayn tizimi.
///
/// Android 7+ qurilmalarda yuqori tezlik va batareya tejamkorligi uchun
/// og‘ir `BackdropFilter` blur o‘rniga yarim shaffof oq qatlam + nozik oq chegara
/// + yumshoq soya ishlatiladi.
class GlassTheme {
  GlassTheme._();

  // Fon gradient ranglari (och ko‘k -> lavanda -> mayin pushti)
  static const Color bgStart = Color(0xFFE7F0FF);
  static const Color bgMiddle = Color(0xFFEEE9FF);
  static const Color bgEnd = Color(0xFFF8EDFF);

  // Asosiy aksent ranglar
  static const Color primary = Color(0xFF5865F2);
  static const Color sky = Color(0xFF4DA8FF);
  static const Color lavender = Color(0xFF8B6EFF);
  static const Color rose = Color(0xFFEC6CB9);
  static const Color mint = Color(0xFF10B981);
  static const Color amber = Color(0xFFF59E0B);

  // Matn ranglari
  static const Color ink = Color(0xFF161E46);
  static const Color inkMuted = Color(0xFF64748B);

  // Karta sirtlari
  static const Color surface = Color(0xCCFFFFFF); // ~80% oq
  static const Color surfaceStrong = Color(0xE6FFFFFF); // ~90% oq
  static const Color border = Color(0xF2FFFFFF); // nozik yorug‘ chegara
  static const Color shadow = Color(0x145865F2); // yengil indigo soya

  static const double cardRadius = 22;
  static const double badgeRadius = 14;

  static const LinearGradient backgroundGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [bgStart, bgMiddle, bgEnd],
  );

  static const LinearGradient primaryGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [primary, lavender],
  );

  static ThemeData buildTheme() {
    final scheme = ColorScheme.fromSeed(
      seedColor: primary,
      brightness: Brightness.light,
    ).copyWith(
      primary: primary,
      secondary: lavender,
      surface: surfaceStrong,
      onSurface: ink,
    );
    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor: Colors.transparent,
      cardTheme: CardThemeData(
        color: surface,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(cardRadius),
          side: const BorderSide(color: border, width: 1.2),
        ),
      ),
      textTheme: const TextTheme(
        headlineMedium: TextStyle(
          color: ink,
          fontWeight: FontWeight.w800,
          letterSpacing: -0.5,
        ),
        titleLarge: TextStyle(
          color: ink,
          fontWeight: FontWeight.w700,
        ),
        titleMedium: TextStyle(
          color: ink,
          fontWeight: FontWeight.w600,
        ),
        bodyMedium: TextStyle(color: ink),
        bodySmall: TextStyle(color: inkMuted),
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: Colors.transparent,
        foregroundColor: ink,
        elevation: 0,
        scrolledUnderElevation: 0,
      ),
    );
  }
}

/// Butun ekran uchun pastel gradient fon qobig‘i.
class GlassScaffold extends StatelessWidget {
  const GlassScaffold({
    super.key,
    required this.body,
    this.appBar,
    this.bottomNavigationBar,
    this.floatingActionButton,
  });

  final Widget body;
  final PreferredSizeWidget? appBar;
  final Widget? bottomNavigationBar;
  final Widget? floatingActionButton;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: const BoxDecoration(gradient: GlassTheme.backgroundGradient),
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: appBar,
        body: body,
        bottomNavigationBar: bottomNavigationBar,
        floatingActionButton: floatingActionButton,
      ),
    );
  }
}

/// Qayta ishlatiladigan yarim shaffof shisha kartochka.
class GlassCard extends StatelessWidget {
  const GlassCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.radius = GlassTheme.cardRadius,
    this.onTap,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final content = Container(
      padding: padding,
      decoration: BoxDecoration(
        color: GlassTheme.surface,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: GlassTheme.border, width: 1.2),
        boxShadow: const [
          BoxShadow(
            color: GlassTheme.shadow,
            blurRadius: 20,
            offset: Offset(0, 8),
          ),
        ],
      ),
      child: child,
    );
    if (onTap == null) return content;
    return Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(radius),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(radius),
        child: content,
      ),
    );
  }
}

/// Pastel holat yorlig‘i (`Tasdiqlangan`, `Jarayonda`, `Qoralama`, `Bekor qilingan`).
class GlassStatusPill extends StatelessWidget {
  const GlassStatusPill({super.key, required this.status});

  final String status;

  @override
  Widget build(BuildContext context) {
    final (label, bg, fg) = switch (status.toUpperCase()) {
      'COMPLETED' || 'POSTED' || 'APPROVED' => (
          'Tasdiqlangan',
          const Color(0xFFD1FAE5),
          const Color(0xFF047857),
        ),
      'PARTIAL' || 'PROCESSING' => (
          'Qisman',
          const Color(0xFFDBEAFE),
          const Color(0xFF1D4ED8),
        ),
      'CANCELLED' => (
          'Bekor qilingan',
          const Color(0xFFFCE7F3),
          const Color(0xFFBE185D),
        ),
      _ => (
          'Qoralama',
          const Color(0xFFEDE9FE),
          const Color(0xFF6D28D9),
        ),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: fg,
          fontSize: 12,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

/// 4/2x2 KPI kartochka (rangli ikonka + katta raqam + trend ko‘rsatkichi).
class GlassKpiCard extends StatelessWidget {
  const GlassKpiCard({
    super.key,
    required this.title,
    required this.value,
    required this.icon,
    required this.accent,
    this.trendText,
    this.trendPositive = true,
    this.subtitle,
    this.onTap,
  });

  final String title;
  final String value;
  final IconData icon;
  final Color accent;
  final String? trendText;
  final bool trendPositive;
  final String? subtitle;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final trendColor = trendPositive ? GlassTheme.mint : GlassTheme.rose;
    return GlassCard(
      onTap: onTap,
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: accent.withValues(alpha: 0.16),
              borderRadius: BorderRadius.circular(GlassTheme.badgeRadius),
            ),
            child: Icon(icon, color: accent, size: 20),
          ),
          const SizedBox(height: 12),
          Text(
            title,
            style: const TextStyle(
              color: GlassTheme.inkMuted,
              fontSize: 12,
              fontWeight: FontWeight.w500,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: 4),
          Text(
            value,
            style: const TextStyle(
              color: GlassTheme.ink,
              fontSize: 20,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.4,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          if (trendText != null || subtitle != null) ...[
            const SizedBox(height: 6),
            Row(
              children: [
                if (trendText != null) ...[
                  Icon(
                    trendPositive ? Icons.arrow_upward : Icons.arrow_downward,
                    size: 13,
                    color: trendColor,
                  ),
                  const SizedBox(width: 2),
                  Text(
                    trendText!,
                    style: TextStyle(
                      color: trendColor,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
                if (subtitle != null) ...[
                  if (trendText != null) const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      subtitle!,
                      style: const TextStyle(
                        color: GlassTheme.inkMuted,
                        fontSize: 11,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// Gorizontal progress chizig‘i (xarajatlar ulushi yoki oy yopish nazorati).
class GlassProgressRow extends StatelessWidget {
  const GlassProgressRow({
    super.key,
    required this.label,
    required this.valueText,
    required this.progress,
    required this.color,
    this.icon,
  });

  final String label;
  final String valueText;
  final double progress; // 0.0 .. 1.0
  final Color color;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final clamped = progress.clamp(0.0, 1.0);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          if (icon != null) ...[
            Container(
              width: 30,
              height: 30,
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(icon, color: color, size: 16),
            ),
            const SizedBox(width: 10),
          ],
          Expanded(
            flex: 3,
            child: Text(
              label,
              style: const TextStyle(
                color: GlassTheme.ink,
                fontSize: 13,
                fontWeight: FontWeight.w500,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            flex: 4,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(999),
              child: Container(
                height: 8,
                color: GlassTheme.ink.withValues(alpha: 0.07),
                alignment: Alignment.centerLeft,
                child: FractionallySizedBox(
                  widthFactor: clamped,
                  child: Container(
                    decoration: BoxDecoration(
                      color: color,
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 10),
          SizedBox(
            width: 58,
            child: Text(
              valueText,
              textAlign: TextAlign.right,
              style: const TextStyle(
                color: GlassTheme.ink,
                fontSize: 12,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
