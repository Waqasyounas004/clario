import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/constants/app_strings.dart';
import '../../../core/constants/input_limits.dart';
import '../../../data/repositories/news_repository.dart';
import '../../../viewmodels/check_viewmodel.dart';
import '../../../core/errors/app_error.dart';
import '../../widgets/analysis_result_tiles.dart';
import '../../widgets/error_view.dart';
import '../../widgets/responsive_center.dart';

/// Check tab: the user pastes a headline or news text; the fake news, clickbait and
/// category models check it.
class CheckScreen extends StatelessWidget {
  const CheckScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider(
      create: (ctx) => CheckViewModel(ctx.read<NewsRepository>()),
      child: const _CheckView(),
    );
  }
}

class _CheckView extends StatefulWidget {
  const _CheckView();

  @override
  State<_CheckView> createState() => _CheckViewState();
}

class _CheckViewState extends State<_CheckView> {
  final _formKey = GlobalKey<FormState>();

  /// No red errors while typing for the first time; live checks after the first submit.
  AutovalidateMode _autovalidate = AutovalidateMode.disabled;
  final _ctrl = TextEditingController();

  static const _examples = [
    'Government announces new budget with higher spending on schools and hospitals',
    "You won't believe what this celebrity did after the award show!",
    'Scientists confirm drinking hot water cures all diseases, doctors shocked',
  ];

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _check() {
    if (context.read<CheckViewModel>().isLoading) return; // no double submits
    setState(() => _autovalidate = AutovalidateMode.onUserInteraction);
    if (!_formKey.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    context.read<CheckViewModel>().check(_ctrl.text);
  }

  void _clear() {
    _ctrl.clear();
    context.read<CheckViewModel>().clear();
  }

  @override
  Widget build(BuildContext context) {
    final vm = context.watch<CheckViewModel>();
    final theme = Theme.of(context);
    final r = vm.result;

    return Scaffold(
      appBar: AppBar(title: const Text(AppStrings.checkTitle)),
      body: ListView(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.xl),
        children: [
          ResponsiveCenter(
            maxWidth: 800,
            child: Form(
              key: _formKey,
              autovalidateMode: _autovalidate,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(AppStrings.checkIntro, style: theme.textTheme.bodyLarge?.copyWith(color: AppColors.textMuted)),
                  const SizedBox(height: AppSpacing.l),
                  TextFormField(
                    controller: _ctrl,
                    minLines: 3,
                    maxLines: 8,
                    maxLength: InputLimits.checkTextMax, // shows the "x / 5000" counter
                    keyboardType: TextInputType.multiline,
                    textInputAction: TextInputAction.newline,
                    validator: CheckViewModel.validate,
                    decoration: const InputDecoration(hintText: AppStrings.checkHint),
                  ),
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      Expanded(
                        child: FilledButton.icon(
                          onPressed: vm.isLoading ? null : _check,
                          icon: vm.isLoading
                              ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                              : const Icon(Icons.fact_check),
                          label: Text(vm.isLoading ? AppStrings.checking : AppStrings.checkButton),
                          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                        ),
                      ),
                      const SizedBox(width: 8),
                      OutlinedButton(
                        onPressed: vm.isLoading ? null : _clear,
                        style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
                        child: const Text(AppStrings.clear),
                      ),
                    ],
                  ),
                  if (r == null && vm.error == null) ...[
                    const SizedBox(height: AppSpacing.xl),
                    Text(AppStrings.checkExamples, style: theme.textTheme.titleSmall),
                    const SizedBox(height: AppSpacing.s),
                    for (final e in _examples)
                      Padding(
                        padding: const EdgeInsets.only(bottom: AppSpacing.s),
                        child: Card(
                          clipBehavior: Clip.antiAlias,
                          child: ListTile(
                            leading: const Icon(Icons.format_quote_outlined, size: 20),
                            title: Text(e, style: theme.textTheme.bodyMedium),
                            trailing: const Icon(Icons.north_west, size: 16),
                            onTap: () => _ctrl.text = e,
                          ),
                        ),
                      ),
                  ],
                  if (vm.error != null) ...[
                    const SizedBox(height: 16),
                    ErrorBanner(
                      error: vm.error!,
                      onAction: (a) {
                        if (a == ErrorAction.tryAgain) _check();
                      },
                    ),
                  ],
                  if (r != null) ...[
                    const SizedBox(height: AppSpacing.xl),
                    Text(AppStrings.aiAnalysis,
                        style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                    const SizedBox(height: 4),
                    Text(AppStrings.aiAnalysisNote, style: theme.textTheme.bodySmall),
                    const SizedBox(height: 12),
                    FakeNewsTile(result: r.fakeNews),
                    ClickbaitTile(result: r.clickbait),
                    CategoryTile(result: r.category),
                    Text(AppStrings.checkClickbaitNote, style: theme.textTheme.bodySmall),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
