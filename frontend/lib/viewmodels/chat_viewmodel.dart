import 'package:flutter/foundation.dart';

import '../core/errors/app_error.dart';
import '../core/errors/error_mapper.dart';
import '../core/utils/input_sanitizer.dart';
import '../core/utils/validators.dart';
import '../data/models/chat_message.dart';

/// ONE conversation: the general chat, or a chat about one article.
/// Kept in memory only; cleared by "New chat" and on logout (see [ChatStore]).
class ChatViewModel extends ChangeNotifier {
  ChatViewModel(this._api, {this.article});

  final ChatApi _api;
  final ChatArticle? article;

  /// The chat function accepts at most 20 messages per request.
  static const int maxHistory = 20;

  /// "X messages left today" is shown below this number.
  static const int showRemainingBelow = 10;

  final List<ChatMessage> _messages = [];
  bool _waiting = false;
  int? _remainingToday;
  AppError? _limitError;
  int _epoch = 0; // bumped by clear(): answers to an old conversation are ignored
  int _nextId = 0;
  String _draft = '';
  int _draftVersion = 0;
  bool _disposed = false;

  List<ChatMessage> get messages => List.unmodifiable(_messages);
  bool get isEmpty => _messages.isEmpty;
  bool get isWaiting => _waiting;

  /// Daily limit reached: the input is disabled and [limitError] is shown.
  bool get isLimited => _limitError != null;
  AppError? get limitError => _limitError;
  int? get remainingToday => _remainingToday;
  bool get showRemaining => !isLimited && _remainingToday != null && _remainingToday! < showRemainingBelow;
  bool get canSend => !_waiting && !isLimited;

  /// Text to put into the input box (e.g. from Search: "Ask Clario about ...").
  String get draft => _draft;
  int get draftVersion => _draftVersion;

  void setDraft(String text) {
    _draft = text;
    _draftVersion++;
    _notify();
  }

  /// Sends [text]. Returns false when nothing was sent (busy, limit reached, or the text is
  /// empty / only symbols after sanitizing). The screen shows the validation text itself.
  Future<bool> send(String text) async {
    if (!canSend) return false;
    final clean = InputSanitizer.clean(text);
    if (Validators.chatMessage(clean) != null) return false;
    final message = ChatMessage(
      id: 'm${_nextId++}',
      role: ChatRole.user,
      text: clean,
      createdAt: DateTime.now(),
      status: ChatStatus.sending,
    );
    _messages.add(message);
    await _request(message.id);
    return true;
  }

  /// Sends a failed message again (it moves to the end of the conversation).
  Future<void> retry(String messageId) async {
    if (!canSend) return;
    final i = _messages.indexWhere((m) => m.id == messageId && m.status == ChatStatus.failed);
    if (i < 0) return;
    final failed = _messages.removeAt(i);
    _messages.add(failed.copyWith(status: ChatStatus.sending));
    await _request(failed.id);
  }

  Future<void> _request(String messageId) async {
    final epoch = _epoch;
    _waiting = true;
    _notify();
    try {
      final reply = await _api.chat(_history(), article: article);
      if (epoch != _epoch) return;
      _replace(messageId, (m) => m.copyWith(status: ChatStatus.sent));
      _messages.add(ChatMessage(
        id: 'm${_nextId++}',
        role: ChatRole.assistant,
        text: reply.reply,
        createdAt: DateTime.now(),
        sources: reply.sources,
      ));
      if (reply.remainingToday != null) _remainingToday = reply.remainingToday;
    } catch (e, st) {
      if (epoch != _epoch) return;
      final error = ErrorMapper.handle(e, st);
      if (error.kind == ErrorKind.limit) {
        _limitError = error;
        _remainingToday = 0;
      }
      _replace(messageId, (m) => m.copyWith(status: ChatStatus.failed, error: error));
    } finally {
      if (epoch == _epoch) {
        _waiting = false;
        _notify();
      }
    }
  }

  /// The messages sent to the assistant: successful ones + the one being sent, the last 20.
  List<ChatMessage> _history() {
    final usable = _messages.where((m) => m.status != ChatStatus.failed).toList();
    return usable.length > maxHistory ? usable.sublist(usable.length - maxHistory) : usable;
  }

  void _replace(String id, ChatMessage Function(ChatMessage) change) {
    final i = _messages.indexWhere((m) => m.id == id);
    if (i >= 0) _messages[i] = change(_messages[i]);
  }

  /// "New chat". The daily limit stays (it is per day, not per conversation).
  void clear() {
    _epoch++;
    _messages.clear();
    _waiting = false;
    _notify();
  }

  /// Logout: forget everything, including the limit state of this user.
  void reset() {
    _remainingToday = null;
    _limitError = null;
    _draft = '';
    clear();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

/// All conversations while the app is open: one general chat + one per article.
/// Cleared when the user logs out or another user logs in.
class ChatStore extends ChangeNotifier {
  ChatStore(this._api) : general = ChatViewModel(_api);

  final ChatApi _api;
  final ChatViewModel general;
  final Map<String, ChatViewModel> _articles = {};
  String? _userId;
  int _openGeneralRequests = 0;

  /// Goes up when another screen asks to open the general chat (MainShell switches tab).
  int get openGeneralRequests => _openGeneralRequests;

  ChatViewModel forArticle(ChatArticle article) =>
      _articles.putIfAbsent(article.key, () => ChatViewModel(_api, article: article));

  @visibleForTesting
  int get articleChats => _articles.length;

  /// Opens the general chat with [text] in the input box (not sent).
  void openGeneralWith(String text) {
    general.setDraft(text);
    _openGeneralRequests++;
    notifyListeners();
  }

  /// Called whenever the logged-in user may have changed.
  void syncUser(String? userId) {
    if (userId == _userId) return;
    final hadUser = _userId != null;
    _userId = userId;
    if (hadUser) clearAll();
  }

  void clearAll() {
    general.reset();
    for (final vm in _articles.values) {
      vm.reset();
    }
    _articles.clear();
    notifyListeners();
  }
}
