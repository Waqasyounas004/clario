import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../../core/theme/app_colors.dart';
import '../../widgets/app_logo.dart';
import '../../../core/constants/app_strings.dart';
import '../../../core/constants/input_limits.dart';
import '../../../core/errors/error_messages.dart';
import '../../../core/routes/app_routes.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/utils/validators.dart';
import '../../../data/models/chat_message.dart';
import '../../../viewmodels/chat_viewmodel.dart';
import '../../widgets/error_view.dart';

/// Chat with the Clario assistant: the general chat ("Ask" tab) or a chat about one article.
class ChatScreen extends StatelessWidget {
  const ChatScreen.general({super.key}) : article = null;

  const ChatScreen.article({super.key, required ChatArticle this.article});

  final ChatArticle? article;

  @override
  Widget build(BuildContext context) {
    final store = context.read<ChatStore>();
    final vm = article == null ? store.general : store.forArticle(article!);
    return ChangeNotifierProvider<ChatViewModel>.value(
      value: vm,
      child: _ChatView(title: article?.title ?? AppStrings.chatTitle, isArticle: article != null),
    );
  }
}

class _ChatView extends StatefulWidget {
  const _ChatView({required this.title, required this.isArticle});

  final String title;
  final bool isArticle;

  @override
  State<_ChatView> createState() => _ChatViewState();
}

class _ChatViewState extends State<_ChatView> {
  final _input = TextEditingController();
  final _scroll = ScrollController();
  late final FocusNode _focus = FocusNode(onKeyEvent: _onKey);
  late ChatViewModel _vm;
  int _seenDraft = 0;
  int _seenMessages = 0;
  String? _inputError;

  /// Enter sends on web and desktop; Shift+Enter makes a new line.
  static bool get _enterSends =>
      kIsWeb ||
      const {TargetPlatform.windows, TargetPlatform.macOS, TargetPlatform.linux}.contains(defaultTargetPlatform);

  @override
  void initState() {
    super.initState();
    _vm = context.read<ChatViewModel>();
    _vm.addListener(_onVmChange);
    _onVmChange();
  }

  @override
  void didUpdateWidget(covariant _ChatView oldWidget) {
    super.didUpdateWidget(oldWidget);
    final vm = context.read<ChatViewModel>();
    if (!identical(vm, _vm)) {
      _vm.removeListener(_onVmChange);
      _vm = vm..addListener(_onVmChange);
    }
  }

  @override
  void dispose() {
    _vm.removeListener(_onVmChange);
    _input.dispose();
    _scroll.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _onVmChange() {
    // A draft from another screen (Search -> "Ask Clario about ...").
    if (_vm.draftVersion != _seenDraft) {
      _seenDraft = _vm.draftVersion;
      if (_vm.draft.isNotEmpty) {
        _input.text = _vm.draft;
        _input.selection = TextSelection.collapsed(offset: _input.text.length);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _focus.requestFocus();
        });
      }
    }
    // New message or typing indicator -> show the newest (the list is reversed: newest at 0).
    final count = _vm.messages.length + (_vm.isWaiting ? 1 : 0);
    if (count != _seenMessages) {
      _seenMessages = count;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _scroll.hasClients) {
          _scroll.animateTo(0, duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
        }
      });
    }
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (!_enterSends || event is! KeyDownEvent) return KeyEventResult.ignored;
    final enter = event.logicalKey == LogicalKeyboardKey.enter || event.logicalKey == LogicalKeyboardKey.numpadEnter;
    if (!enter || HardwareKeyboard.instance.isShiftPressed) return KeyEventResult.ignored;
    _send();
    return KeyEventResult.handled;
  }

  Future<void> _send([String? text]) async {
    final value = text ?? _input.text;
    if (value.trim().isEmpty || !_vm.canSend) return;
    final error = Validators.chatMessage(value);
    if (error != null) {
      setState(() => _inputError = error);
      return;
    }
    if (text == null) _input.clear();
    setState(() => _inputError = null);
    await _vm.send(value);
  }

  Future<void> _newChat() async {
    if (!_vm.isEmpty) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text(AppStrings.chatNewConfirmTitle),
          content: const Text(AppStrings.chatNewConfirmText),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text(AppStrings.cancel)),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text(AppStrings.chatNewConfirm)),
          ],
        ),
      );
      if (ok != true || !mounted) return;
    }
    _vm.clear();
    _input.clear();
    setState(() => _inputError = null);
  }

  @override
  Widget build(BuildContext context) {
    final vm = context.watch<ChatViewModel>();
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: Text(widget.title, maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: [
          IconButton(
            tooltip: AppStrings.chatNew,
            icon: const Icon(Icons.add_comment_outlined),
            onPressed: vm.isEmpty && !vm.isWaiting ? null : _newChat,
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          // One centred column (messages + input) with a max width on wide screens.
          child: ConstrainedBox(
            key: const ValueKey('chat-column'),
            constraints: const BoxConstraints(maxWidth: _ChatLayout.columnMaxWidth),
            child: Column(
              children: [
                Expanded(
                  child: vm.isEmpty && !vm.isWaiting
                      ? _EmptyState(isArticle: widget.isArticle, enabled: vm.canSend, onPick: _send)
                      : _MessageList(vm: vm, controller: _scroll),
                ),
                if (vm.isLimited)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                    child: ErrorBanner(error: vm.limitError!),
                  )
                else if (vm.showRemaining)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(AppStrings.chatRemaining(vm.remainingToday!), style: theme.textTheme.bodySmall),
                  ),
                _InputBar(
                  controller: _input,
                  focusNode: _focus,
                  enabled: !vm.isLimited,
                  waiting: vm.isWaiting,
                  errorText: _inputError,
                  onChanged: () {
                    if (_inputError != null) setState(() => _inputError = null);
                  },
                  onSend: () => _send(),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                  child: Text(
                    AppStrings.chatDisclaimer,
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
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

/// Chat sizes (Step 7b: bubbles wrap inside ~70 % of the column, max 640 px).
class _ChatLayout {
  static const double columnMaxWidth = 900;
  static const double bubbleFraction = 0.7;
  static const double bubbleMaxWidth = 640;
  static const double listPadding = 12;

  static double bubbleWidth(double columnWidth) {
    final w = columnWidth * bubbleFraction;
    return w < bubbleMaxWidth ? w : bubbleMaxWidth;
  }
}

// ------------------------------------------------------------------ empty state

class _EmptyState extends StatelessWidget {
  const _EmptyState({required this.isArticle, required this.enabled, required this.onPick});

  final bool isArticle;
  final bool enabled;
  final ValueChanged<String> onPick;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final suggestions = isArticle ? AppStrings.chatSuggestionsArticle : AppStrings.chatSuggestionsGeneral;
    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: Column(
            children: [
              const AppLogo(size: 40),
              const SizedBox(height: 12),
              Text(
                isArticle ? AppStrings.chatIntroArticle : AppStrings.chatIntroGeneral,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyLarge,
              ),
              const SizedBox(height: 20),
              Wrap(
                alignment: WrapAlignment.center,
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final s in suggestions) ActionChip(label: Text(s), onPressed: enabled ? () => onPick(s) : null),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ------------------------------------------------------------------ messages

class _MessageList extends StatelessWidget {
  const _MessageList({required this.vm, required this.controller});

  final ChatViewModel vm;
  final ScrollController controller;

  @override
  Widget build(BuildContext context) {
    final messages = vm.messages;
    final extra = vm.isWaiting ? 1 : 0;
    return LayoutBuilder(
      builder: (context, constraints) {
        final maxBubble = _ChatLayout.bubbleWidth(constraints.maxWidth);
        // Reversed: index 0 is the newest, so the list starts at the bottom.
        return ListView.builder(
          controller: controller,
          reverse: true,
          padding: const EdgeInsets.symmetric(horizontal: _ChatLayout.listPadding, vertical: 12),
          itemCount: messages.length + extra,
          itemBuilder: (context, i) {
            if (vm.isWaiting && i == 0) return const _TypingBubble();
            final m = messages[messages.length - 1 - (i - extra)];
            return _MessageBubble(
              message: m,
              maxWidth: maxBubble,
              canRetry: vm.canSend,
              onRetry: () => vm.retry(m.id),
            );
          },
        );
      },
    );
  }
}

class _MessageBubble extends StatelessWidget {
  const _MessageBubble({
    required this.message,
    required this.maxWidth,
    required this.canRetry,
    required this.onRetry,
  });

  final ChatMessage message;
  final double maxWidth;
  final bool canRetry;
  final VoidCallback onRetry;

  void _copy(BuildContext context) {
    Clipboard.setData(ClipboardData(text: message.text));
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(content: Text(AppStrings.chatCopied)));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isUser = message.isUser;
    final failed = message.status == ChatStatus.failed;
    final error = message.error;

    final bubble = Container(
      key: ValueKey(isUser ? 'chat-bubble-user' : 'chat-bubble-assistant'),
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.l, vertical: AppSpacing.m),
      decoration: BoxDecoration(
        color: isUser ? AppColors.ink : AppColors.surface,
        borderRadius: BorderRadius.only(
          topLeft: const Radius.circular(AppRadius.value),
          topRight: const Radius.circular(AppRadius.value),
          bottomLeft: Radius.circular(isUser ? AppRadius.value : 4),
          bottomRight: Radius.circular(isUser ? 4 : AppRadius.value),
        ),
        border: failed ? Border.all(color: scheme.error) : (isUser ? null : Border.all(color: AppColors.border)),
      ),
      child: SelectableText(
        message.text,
        style: theme.textTheme.bodyLarge?.copyWith(
          color: isUser ? Colors.white : AppColors.text,
          height: 1.5,
        ),
        // Long-press / right-click menu: the normal items + "Copy message" (whole message).
        contextMenuBuilder: (ctx, state) => AdaptiveTextSelectionToolbar.buttonItems(
          anchors: state.contextMenuAnchors,
          buttonItems: [
            ...state.contextMenuButtonItems,
            ContextMenuButtonItem(
              label: AppStrings.chatCopyMessage,
              onPressed: () {
                state.hideToolbar();
                _copy(context);
              },
            ),
          ],
        ),
      ),
    );

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Column(
        crossAxisAlignment: isUser ? CrossAxisAlignment.end : CrossAxisAlignment.start,
        children: [
          // Row + Flexible: the bubble is never wider than the row, and the text wraps
          // inside maxWidth instead of running off the edge.
          Row(
            mainAxisAlignment: isUser ? MainAxisAlignment.end : MainAxisAlignment.start,
            children: [
              Flexible(
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: maxWidth),
                  child: Semantics(
                    label: '${isUser ? AppStrings.chatYouSaid : AppStrings.chatClarioSaid}: ${message.text}',
                    excludeSemantics: true,
                    child: bubble,
                  ),
                ),
              ),
            ],
          ),
          if (message.sources.isNotEmpty)
            ConstrainedBox(
              constraints: BoxConstraints(maxWidth: maxWidth),
              child: _SourceCards(sources: message.sources),
            ),
          if (failed && error != null)
            ConstrainedBox(
              constraints: BoxConstraints(maxWidth: maxWidth),
              child: Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Wrap(
                  alignment: WrapAlignment.end,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 4,
                  children: [
                    Icon(errorIcon(error.kind), size: 16, color: scheme.error),
                    Text(error.message, style: theme.textTheme.bodySmall?.copyWith(color: scheme.error)),
                    if (error.canRetry)
                      TextButton(
                        onPressed: canRetry ? onRetry : null,
                        style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
                        child: const Text(ErrorMessages.actionRetry),
                      ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Compact cards under an answer: the news articles it is based on. Tap -> news detail screen
/// (with our fake news / clickbait / category analysis).
class _SourceCards extends StatelessWidget {
  const _SourceCards({required this.sources});

  final List<ChatSource> sources;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.only(left: 4, bottom: 4),
            child: Text(AppStrings.chatSources, style: theme.textTheme.labelMedium),
          ),
          for (final s in sources) _SourceCard(source: s),
        ],
      ),
    );
  }
}

class _SourceCard extends StatelessWidget {
  const _SourceCard({required this.source});

  final ChatSource source;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final meta = [source.source, Formatters.timeAgo(source.publishedAt)].where((s) => s.isNotEmpty).join('  ·  ');
    return Semantics(
      button: true,
      label: AppStrings.chatSourceLabel(source.title, source.source),
      excludeSemantics: true,
      child: Card(
        key: ValueKey('chat-source-${source.url}'),
        margin: const EdgeInsets.only(bottom: 6),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => Navigator.pushNamed(context, AppRoutes.newsDetail, arguments: source.toNewsArticle()),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Row(
              children: [
                if (source.index != null) ...[
                  CircleAvatar(
                    radius: 11,
                    backgroundColor: theme.colorScheme.primaryContainer,
                    child: Text('${source.index}', style: theme.textTheme.labelSmall),
                  ),
                  const SizedBox(width: 10),
                ],
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(source.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600)),
                      const SizedBox(height: 2),
                      Text(meta, maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.bodySmall),
                    ],
                  ),
                ),
                const Icon(Icons.chevron_right),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// "Clario is typing" bubble with three pulsing dots.
class _TypingBubble extends StatefulWidget {
  const _TypingBubble();

  @override
  State<_TypingBubble> createState() => _TypingBubbleState();
}

class _TypingBubbleState extends State<_TypingBubble> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1200))
    ..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Align(
      alignment: Alignment.centerLeft,
      child: Semantics(
        label: AppStrings.chatTyping,
        liveRegion: true,
        child: Container(
          margin: const EdgeInsets.symmetric(vertical: 4),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          decoration: BoxDecoration(
            color: AppColors.surface,
            border: Border.all(color: AppColors.border),
            borderRadius: const BorderRadius.only(
              topLeft: Radius.circular(AppRadius.value),
              topRight: Radius.circular(AppRadius.value),
              bottomRight: Radius.circular(AppRadius.value),
              bottomLeft: Radius.circular(4),
            ),
          ),
          child: AnimatedBuilder(
            animation: _c,
            builder: (_, __) => Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (var i = 0; i < 3; i++)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 2),
                    child: Opacity(
                      opacity: 0.3 + 0.7 * (((_c.value * 3 - i) % 3) < 1 ? 1 : 0),
                      child: CircleAvatar(radius: 4, backgroundColor: scheme.onSurfaceVariant),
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

// ------------------------------------------------------------------ input

class _InputBar extends StatelessWidget {
  const _InputBar({
    required this.controller,
    required this.focusNode,
    required this.enabled,
    required this.waiting,
    required this.errorText,
    required this.onChanged,
    required this.onSend,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final bool enabled;
  final bool waiting;
  final String? errorText;
  final VoidCallback onChanged;
  final VoidCallback onSend;

  /// The counter appears only near the limit.
  static const int _showCounterFrom = 1800;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 8, 4),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: _ChatLayout.columnMaxWidth),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: TextField(
                  controller: controller,
                  focusNode: focusNode,
                  enabled: enabled,
                  minLines: 1,
                  maxLines: 5,
                  maxLength: InputLimits.chatMessageMax,
                  maxLengthEnforcement: MaxLengthEnforcement.enforced,
                  keyboardType: TextInputType.multiline,
                  textInputAction: TextInputAction.newline,
                  textCapitalization: TextCapitalization.sentences,
                  onChanged: (_) => onChanged(),
                  buildCounter: (_, {required currentLength, required isFocused, maxLength}) =>
                      currentLength >= _showCounterFrom ? Text('$currentLength/$maxLength') : null,
                  decoration: InputDecoration(
                    hintText: AppStrings.chatHint,
                    errorText: errorText,
                    isDense: true,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              ValueListenableBuilder<TextEditingValue>(
                valueListenable: controller,
                builder: (context, value, _) {
                  final canPress = enabled && !waiting && value.text.trim().isNotEmpty;
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 2),
                    child: IconButton.filled(
                      tooltip: AppStrings.chatSend,
                      onPressed: canPress ? onSend : null,
                      icon: waiting
                          ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.4))
                          : const Icon(Icons.send_rounded),
                    ),
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}
