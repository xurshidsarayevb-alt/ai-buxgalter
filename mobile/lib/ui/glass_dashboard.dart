import 'package:flutter/material.dart';

import 'glass_theme.dart';

/// Bosh sahifa dashboard uchun ma’lumot modeli.
class GlassDashboardData {
  const GlassDashboardData({
    required this.organization,
    required this.periodLabel,
    required this.revenueText,
    required this.cashText,
    required this.profitText,
    required this.debtsText,
    this.revenueTrend,
    this.cashTrend,
    this.profitTrend,
    this.debtsTrend,
    this.closeSteps = const [],
    this.recentDocuments = const [],
  });

  final String organization;
  final String periodLabel;
  final String revenueText;
  final String cashText;
  final String profitText;
  final String debtsText;
  final String? revenueTrend;
  final String? cashTrend;
  final String? profitTrend;
  final String? debtsTrend;

  /// `NasFxRevaluation.buildMonthCloseChecklist(...)['steps']` bilan mos.
  final List<Map<String, dynamic>> closeSteps;

  /// Oxirgi hujjatlar: `{number, party, amount, status}`.
  final List<Map<String, dynamic>> recentDocuments;
}

/// Referens dizaynga mos responsiv bosh sahifa (telefonda 2x2, planshetda 4 ustun).
class GlassDashboardView extends StatelessWidget {
  const GlassDashboardView({
    super.key,
    required this.data,
    this.onOpenCloseChecklist,
    this.onOpenDocuments,
  });

  final GlassDashboardData data;
  final VoidCallback? onOpenCloseChecklist;
  final VoidCallback? onOpenDocuments;

  @override
  Widget build(BuildContext context) {
    final completedSteps =
        data.closeSteps.where((s) => s['done'] == true).length;
    final totalSteps = data.closeSteps.isEmpty ? 5 : data.closeSteps.length;
    final closeRatio = totalSteps == 0 ? 0.0 : completedSteps / totalSteps;

    return GlassScaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              data.organization,
              style: const TextStyle(
                color: GlassTheme.inkMuted,
                fontSize: 12,
                fontWeight: FontWeight.w500,
              ),
            ),
            const Text(
              'Moliya boshqaruv paneli',
              style: TextStyle(
                color: GlassTheme.ink,
                fontSize: 19,
                fontWeight: FontWeight.w800,
              ),
            ),
          ],
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: GlassCard(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              radius: 999,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.calendar_today_outlined,
                    size: 13,
                    color: GlassTheme.primary,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    data.periodLabel,
                    style: const TextStyle(
                      color: GlassTheme.ink,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
      body: LayoutBuilder(
        builder: (context, constraints) {
          final isWide = constraints.maxWidth >= 720;
          final kpiCols = isWide ? 4 : 2;
          return SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                GridView.count(
                  crossAxisCount: kpiCols,
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  mainAxisSpacing: 12,
                  crossAxisSpacing: 12,
                  childAspectRatio: isWide ? 1.35 : 1.18,
                  children: [
                    GlassKpiCard(
                      title: 'Tushum',
                      value: data.revenueText,
                      icon: Icons.trending_up_rounded,
                      accent: GlassTheme.primary,
                      trendText: data.revenueTrend,
                      subtitle: 'shu davr',
                    ),
                    GlassKpiCard(
                      title: 'Kassa va bank',
                      value: data.cashText,
                      icon: Icons.account_balance_wallet_outlined,
                      accent: GlassTheme.sky,
                      trendText: data.cashTrend,
                      subtitle: 'joriy qoldiq',
                    ),
                    GlassKpiCard(
                      title: 'Sof foyda',
                      value: data.profitText,
                      icon: Icons.auto_graph_rounded,
                      accent: GlassTheme.lavender,
                      trendText: data.profitTrend,
                      subtitle: '9910 natija',
                    ),
                    GlassKpiCard(
                      title: 'Qarzlar',
                      value: data.debtsText,
                      icon: Icons.receipt_long_outlined,
                      accent: GlassTheme.rose,
                      trendText: data.debtsTrend,
                      trendPositive: false,
                      subtitle: '4010 / 6010',
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                GlassCard(
                  onTap: onOpenCloseChecklist,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Icon(
                            Icons.task_alt_rounded,
                            color: GlassTheme.primary,
                            size: 20,
                          ),
                          const SizedBox(width: 8),
                          const Expanded(
                            child: Text(
                              'Oy yopish nazorati',
                              style: TextStyle(
                                color: GlassTheme.ink,
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          Text(
                            '$completedSteps / $totalSteps',
                            style: const TextStyle(
                              color: GlassTheme.primary,
                              fontSize: 13,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      GlassProgressRow(
                        label: 'Umumiy tayyorgarlik',
                        valueText: '${(closeRatio * 100).round()}%',
                        progress: closeRatio,
                        color: GlassTheme.primary,
                      ),
                      for (final step in data.closeSteps)
                        GlassProgressRow(
                          label: step['title']?.toString() ?? '',
                          valueText: step['done'] == true ? 'Tayyor' : 'Kutmoqda',
                          progress: step['done'] == true ? 1.0 : 0.15,
                          color: step['done'] == true
                              ? GlassTheme.mint
                              : GlassTheme.amber,
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                GlassCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Icon(
                            Icons.description_outlined,
                            color: GlassTheme.lavender,
                            size: 20,
                          ),
                          const SizedBox(width: 8),
                          const Expanded(
                            child: Text(
                              'Oxirgi hujjatlar',
                              style: TextStyle(
                                color: GlassTheme.ink,
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          if (onOpenDocuments != null)
                            TextButton(
                              onPressed: onOpenDocuments,
                              child: const Text('Barchasi'),
                            ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      if (data.recentDocuments.isEmpty)
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 16),
                          child: Text(
                            'Hozircha hujjatlar yo‘q.',
                            style: TextStyle(color: GlassTheme.inkMuted),
                          ),
                        )
                      else
                        for (final doc in data.recentDocuments)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 8),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        doc['number']?.toString() ?? '—',
                                        style: const TextStyle(
                                          color: GlassTheme.ink,
                                          fontWeight: FontWeight.w700,
                                          fontSize: 13,
                                        ),
                                      ),
                                      if ((doc['party']?.toString() ?? '')
                                          .isNotEmpty)
                                        Text(
                                          doc['party'].toString(),
                                          style: const TextStyle(
                                            color: GlassTheme.inkMuted,
                                            fontSize: 12,
                                          ),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  doc['amount']?.toString() ?? '0.00',
                                  style: const TextStyle(
                                    color: GlassTheme.ink,
                                    fontWeight: FontWeight.w700,
                                    fontSize: 13,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                GlassStatusPill(
                                  status: doc['status']?.toString() ?? 'DRAFT',
                                ),
                              ],
                            ),
                          ),
                    ],
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
