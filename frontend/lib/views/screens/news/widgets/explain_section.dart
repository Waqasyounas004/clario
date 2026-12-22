import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../core/constants/app_strings.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/errors/error_messages.dart';
import '../../../../data/models/news_article.dart';
import '../../../../data/models/news_explanation.dart';
import '../../../../data/repositories/news_repository.dart';
import '../../../../data/services/profile_service.dart';
import '../../../../viewmodels/explain_viewmodel.dart';
import '../../../widgets/error_view.dart';

/// "AI summary" card: 3 level buttons + the AI explanation.
/// Owns its own ExplainViewModel, so every article starts fresh. Loads automatically at the
/// user's preferred level as soon as the detail screen opens.
class ExplainSection extends StatelessWidget {
  const ExplainSection({super.key, required this.article});

  final NewsArticle article;

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider(
      create: (ctx) {
        LevelPreference? preference;
        try {
          preference = ctx.read<LevelPreference>();
        } on ProviderNotFoundException {
          preference = null; // e.g. widget tests without a profile: beginner, not remembered
        }
        return ExplainViewModel(ctx.read<NewsRepository>(), article, preference: preference)..start();
      },
      child: const _ExplainCard(),
    );
  }
}

class _ExplainCard extends StatefulWidget {
  const _ExplainCard();

  @override
  State<_ExplainCard> createState() => _ExplainCardState();
}

class _ExplainCardState extends State<_ExplainCard> {
  late final ExplainViewModel _vm;
  int _shownFailures = 0;

  @override
  void initState() {
    super.initState();
    _vm = context.read<ExplainViewModel>();
    _vm.addListener(_onChange);
  }

  /// A failed explanation is a background problem: snackbar with "Retry" (when it can be retried).
  void _onChange() {
    if (_vm.failures == _shownFailures) return;
    _shownFailures = _vm.failures;
    final error = _vm.error;
    if (!mounted || error == null || error.sessionExpired) return; // expired -> Login screen
    showErrorSnackBar(context, error, onRetry: _vm.retry);
  }

  @override
  void dispose() {
    _vm.removeListener(_onChange);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final vm = context.watch<ExplainViewModel>();
    final theme = Theme.of(context);
    // AI summary: light violet tint background (the only tinted card in the app).
    return Card(
      color: AppColors.tint,
      shape: RoundedRectangleBorder(borderRadius: AppRadius.all, side: const BorderSide(color: AppColors.tintBorder)),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.l),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.auto_awesome_outlined, color: AppColors.accent, size: 22),
                const SizedBox(width: AppSpacing.s),
                Text(AppStrings.explainTitle, style: theme.textTheme.titleLarge),
              ],
            ),
            const SizedBox(height: AppSpacing.s),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 1),
                  child: Icon(Icons.info_outline, size: 15, color: theme.colorScheme.onSurfaceVariant),
                ),
                const SizedBox(width: 6),
                Expanded(child: Text(AppStrings.explainInfo, style: theme.textTheme.bodySmall)),
              ],
            ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: SegmentedButton<ExplainLevel>(
                emptySelectionAllowed: true,
                showSelectedIcon: false,
                segments: [
                  for (final l in ExplainLevel.values)
                    ButtonSegment(value: l, label: Text(l.label, maxLines: 1, overflow: TextOverflow.ellipsis)),
                ],
                selected: {if (vm.selected != null) vm.selected!},
                onSelectionChanged: (s) {
                  if (s.isNotEmpty) vm.select(s.first);
                },
              ),
            ),
            const SizedBox(height: 12),
            _body(context, vm),
          ],
        ),
      ),
    );
  }

  Widget _body(BuildContext context, ExplainViewModel vm) {
    final theme = Theme.of(context);
    if (vm.isLoading) return const ExplainLoadingView();
    if (vm.selected == null) {
      return Text(AppStrings.explainPick, style: theme.textTheme.bodyMedium);
    }
    final error = vm.error;
    if (error != null) {
      // Short note in the card; the snackbar offers "Retry".
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Row(
          children: [
            Icon(errorIcon(error.kind), color: theme.colorScheme.error),
            const SizedBox(width: 12),
            Expanded(child: Text(error.message, style: theme.textTheme.bodyMedium)),
            if (error.canRetry) TextButton(onPressed: vm.retry, child: const Text(ErrorMessages.actionRetry)),
          ],
        ),
      );
    }
    final e = vm.current;
    if (e == null) return const SizedBox.shrink();
    return _ExplanationView(explanation: e);
  }
}

class _ExplanationView extends StatelessWidget {
  const _ExplanationView({required this.explanation});

  final NewsExplanation explanation;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final e = explanation;
    final heading = theme.textTheme.labelMedium?.copyWith(color: AppColors.textMuted, letterSpacing: 0.8);
    final body = theme.textTheme.bodyLarge?.copyWith(height: 1.5);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (!e.basedOnFullArticle) ...[
          Container(
            key: const ValueKey('explain-preview-notice'),
            width: double.infinity,
            padding: const EdgeInsets.all(AppSpacing.m),
            // Info style (indigo): only a preview of the article was available.
            decoration: BoxDecoration(color: AppColors.infoTint, borderRadius: BorderRadius.circular(8)),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(Icons.info_outline, size: 18, color: AppColors.info),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(AppStrings.explainPreviewOnly,
                      style: theme.textTheme.bodySmall?.copyWith(color: AppColors.info)),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
        ],
        if (e.tldr.isNotEmpty) ...[
          Text(
            e.tldr,
            key: const ValueKey('explain-tldr'),
            style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700, height: 1.35),
          ),
          const SizedBox(height: 10),
        ],
        Text(e.summary, style: body),
        if (e.keyPoints.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.xl),
          Text(AppStrings.explainKeyPoints.toUpperCase(), style: heading),
          const SizedBox(height: AppSpacing.s),
          for (final p in e.keyPoints)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: const Icon(Icons.check, size: 16, color: AppColors.accent),
                  ),
                  const SizedBox(width: 8),
                  Expanded(child: Text(p, style: theme.textTheme.bodyMedium?.copyWith(height: 1.4))),
                ],
              ),
            ),
        ],
        if (e.hardWords.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.xl),
          Text(AppStrings.explainHardWords.toUpperCase(), style: heading),
          const SizedBox(height: 6),
          for (final w in e.hardWords)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Text.rich(
                TextSpan(children: [
                  TextSpan(text: '${w.word}: ', style: const TextStyle(fontWeight: FontWeight.w700)),
                  TextSpan(text: w.meaning),
                ]),
                style: theme.textTheme.bodyMedium?.copyWith(height: 1.4),
              ),
            ),
        ],
        if (e.whyItMatters.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.xl),
          Text(AppStrings.explainWhy.toUpperCase(), style: heading),
          const SizedBox(height: 6),
          Text(e.whyItMatters, style: theme.textTheme.bodyMedium?.copyWith(height: 1.4)),
        ],
        if (e.impact.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.xl),
          Text(AppStrings.explainImpact.toUpperCase(), style: heading),
          const SizedBox(height: 6),
          for (final area in NewsExplanation.impactAreas)
            if (e.impact[area] != null) _ImpactRow(area: area, text: e.impact[area]!),
        ],
      ],
    );
  }
}

/// One "Possible impact" row: icon + area title + text.
class _ImpactRow extends StatelessWidget {
  const _ImpactRow({required this.area, required this.text});

  final String area;
  final String text;

  static const _icons = {
    'political': Icons.account_balance_outlined,
    'economic': Icons.trending_up,
    'social': Icons.groups_outlined,
    'environmental': Icons.eco_outlined,
  };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final title = area[0].toUpperCase() + area.substring(1);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(_icons[area] ?? Icons.info_outline, size: 20, color: AppColors.accent),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: theme.textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w700)),
                const SizedBox(height: 2),
                Text(text, style: theme.textTheme.bodyMedium?.copyWith(height: 1.4)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// While the summary is generated: messages that change over time + a skeleton of the result.
class ExplainLoadingView extends StatefulWidget {
  const ExplainLoadingView({super.key});

  @override
  State<ExplainLoadingView> createState() => _ExplainLoadingViewState();
}

class _ExplainLoadingViewState extends State<ExplainLoadingView> {
  int _step = 0;
  final List<Timer> _timers = [];

  @override
  void initState() {
    super.initState();
    for (var i = 1; i < AppStrings.explainLoadingSteps.length; i++) {
      _timers.add(Timer(AppStrings.explainLoadingAfter[i], () {
        if (mounted) setState(() => _step = i);
      }));
    }
  }

  @override
  void dispose() {
    for (final t in _timers) {
      t.cancel();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final bone = theme.colorScheme.onSurface.withValues(alpha: 0.08);
    Widget bar(double widthFactor, double height) => FractionallySizedBox(
          widthFactor: widthFactor,
          alignment: Alignment.centerLeft,
          child: Container(
            height: height,
            margin: const EdgeInsets.only(bottom: 8),
            decoration: BoxDecoration(color: bone, borderRadius: BorderRadius.circular(6)),
          ),
        );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          liveRegion: true,
          child: Row(
            children: [
              const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2.2)),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  AppStrings.explainLoadingSteps[_step],
                  key: const ValueKey('explain-loading-message'),
                  style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        // Skeleton with the layout of the result: tldr, summary, key points.
        ExcludeSemantics(
          child: Column(
            key: const ValueKey('explain-skeleton'),
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              bar(0.85, 18),
              const SizedBox(height: 6),
              bar(1, 12),
              bar(1, 12),
              bar(0.95, 12),
              bar(0.6, 12),
              const SizedBox(height: 10),
              bar(0.3, 14),
              bar(0.8, 12),
              bar(0.7, 12),
              bar(0.75, 12),
            ],
          ),
        ),
      ],
    );
  }
}
