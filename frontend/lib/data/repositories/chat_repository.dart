import '../models/chat_message.dart';
import '../services/edge_functions_service.dart';

/// Chat goes to the `chat` Edge Function only (no FastAPI fallback). Nothing is stored.
class ChatRepository implements ChatApi {
  ChatRepository(this._functions);

  final EdgeFunctionsService _functions;

  @override
  Future<ChatReply> chat(List<ChatMessage> messages, {ChatArticle? article}) =>
      _functions.chat(messages, article: article);
}
