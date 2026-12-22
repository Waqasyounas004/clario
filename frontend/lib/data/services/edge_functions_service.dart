import 'dart:async';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/errors/app_error.dart';
import '../../core/errors/error_mapper.dart';
import '../../core/errors/error_messages.dart';
import '../models/chat_message.dart';
import '../models/news_article.dart';
import '../models/news_explanation.dart';

/// Thrown when an Edge Function could not be used because of a network problem, a timeout
/// or a server error (5xx). The caller may fall back to the FastAPI backend; otherwise it is
/// shown like any other [AppError].
class EdgeFunctionUnavailable extends AppError {
  EdgeFunctionUnavailable(AppError cause)
      : super(cause.message, kind: cause.kind, canRetry: cause.canRetry, action: cause.action);
}

/// Calls the Clario Supabase Edge Functions. The Supabase client sends the logged-in
/// user's access token automatically; the functions reject requests without it (401).
class EdgeFunctionsService {
  EdgeFunctionsService(this._client);

  final SupabaseClient _client;

  static const Duration _timeout = Duration(seconds: 75);

  /// explain-article: same response shape as FastAPI POST /explain.
  Future<NewsExplanation> explainArticle(NewsArticle article, ExplainLevel level) async {
    final data = await _invoke('explain-article', {
      'url': article.url,
      'title': article.title,
      if (article.description != null) 'description': article.description,
      if (article.content != null) 'content': article.content,
      'level': level.apiValue,
    });
    return NewsExplanation.fromJson(data);
  }

  /// chat: Clario news assistant. [messages] must end with the user's message.
  /// Assistant replies can be longer than the function's 2000-character limit per message,
  /// so older replies are cut to 2000 characters in the history that is sent.
  /// No FastAPI fallback: every failure is thrown as an AppError.
  Future<ChatReply> chat(List<ChatMessage> messages, {ChatArticle? article}) async {
    final data = await _invoke('chat', {
      'messages': [for (final m in messages) m.toJson(maxChars: maxChatChars)],
      if (article != null) 'article': article.toJson(),
    });
    final reply = data['reply'];
    if (reply is! String || reply.trim().isEmpty) throw ErrorMapper.serverError;
    final remaining = data['remaining_today'];
    final rawSources = data['sources'];
    final sources = rawSources is List
        ? rawSources.map(ChatSource.fromJson).whereType<ChatSource>().toList()
        : const <ChatSource>[];
    return ChatReply(
      reply: reply.trim(),
      remainingToday: remaining is int ? remaining : null,
      sources: sources,
    );
  }

  static const int maxChatChars = 2000;

  /// delete-account: permanently deletes the logged-in user (only themselves).
  Future<void> deleteAccount() async {
    final data = await _invoke('delete-account', {'confirm': true});
    if (data['deleted'] != true) {
      throw const AppError(ErrorMessages.deleteFailed,
          kind: ErrorKind.server, canRetry: true, action: ErrorAction.tryAgain);
    }
  }

  Future<Map<String, dynamic>> _invoke(String name, Map<String, dynamic> body) async {
    try {
      final res = await _client.functions.invoke(name, body: body).timeout(_timeout);
      final data = res.data;
      if (data is Map<String, dynamic>) return data;
      throw EdgeFunctionUnavailable(ErrorMapper.serverError);
    } on FunctionsFetchException catch (e, st) {
      throw EdgeFunctionUnavailable(ErrorMapper.map(e, st));
    } on FunctionException catch (e, st) {
      final error = ErrorMapper.map(e, st); // 401 -> session expired, 429 -> limit, 4xx -> readable text
      if (e.status == 0 || e.status >= 500) throw EdgeFunctionUnavailable(error);
      throw error;
    } on TimeoutException catch (e, st) {
      throw EdgeFunctionUnavailable(ErrorMapper.map(e, st));
    }
  }
}
