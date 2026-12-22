import 'dart:async';

import 'package:calrio_app/core/errors/app_error.dart';
import 'package:calrio_app/core/errors/error_mapper.dart';
import 'package:calrio_app/data/models/chat_message.dart';
import 'package:calrio_app/viewmodels/chat_viewmodel.dart';
import 'package:flutter_test/flutter_test.dart';

/// Fake chat service: answers "echo: <last message>", or throws the queued errors.
class FakeChatApi implements ChatApi {
  final List<List<ChatMessage>> calls = [];
  final List<Object> errors = [];
  int? remaining = 39;
  Completer<void>? gate; // when set, replies wait until it completes

  @override
  Future<ChatReply> chat(List<ChatMessage> messages, {ChatArticle? article}) async {
    calls.add(List.of(messages));
    if (gate != null) await gate!.future;
    if (errors.isNotEmpty) throw errors.removeAt(0);
    return ChatReply(reply: 'echo: ${messages.last.text}', remainingToday: remaining);
  }
}

void main() {
  late FakeChatApi api;
  late ChatViewModel vm;

  setUp(() {
    api = FakeChatApi();
    vm = ChatViewModel(api);
  });

  test('send success: user message sent + assistant reply + remainingToday', () async {
    expect(await vm.send('  Hello   there  '), isTrue);
    expect(vm.messages.length, 2);
    expect(vm.messages[0].text, 'Hello there'); // sanitized
    expect(vm.messages[0].status, ChatStatus.sent);
    expect(vm.messages[1].role, ChatRole.assistant);
    expect(vm.messages[1].text, 'echo: Hello there');
    expect(vm.remainingToday, 39);
    expect(vm.showRemaining, isFalse); // only below 10
    expect(vm.isWaiting, isFalse);
  });

  test('"X messages left" only when fewer than 10 remain', () async {
    api.remaining = 9;
    await vm.send('Hello');
    expect(vm.showRemaining, isTrue);
  });

  test('429 disables the input and shows the limit message', () async {
    api.errors.add(const AppError("You've reached today's limit of 40 chat messages. Try again tomorrow.",
        kind: ErrorKind.limit));
    await vm.send('Hello');
    expect(vm.isLimited, isTrue);
    expect(vm.canSend, isFalse);
    expect(vm.limitError!.message, contains('limit'));
    expect(vm.remainingToday, 0);
    expect(await vm.send('Another one'), isFalse); // blocked
    expect(api.calls.length, 1);
  });

  test('429 from the Edge Function (mapped) also disables the input', () async {
    api.errors.add(ErrorMapper.fromHttp(429, {'error': "You've reached today's limit.", 'remaining_today': 0}));
    await vm.send('Hello');
    expect(vm.isLimited, isTrue);
  });

  test('network error -> failed message with Retry; retry works', () async {
    api.errors.add(ErrorMapper.offline);
    await vm.send('Hello');
    expect(vm.messages.single.status, ChatStatus.failed);
    expect(vm.messages.single.error!.canRetry, isTrue);
    expect(vm.canSend, isTrue);

    await vm.retry(vm.messages.single.id);
    expect(vm.messages.length, 2);
    expect(vm.messages[0].status, ChatStatus.sent);
    expect(vm.messages[1].text, 'echo: Hello');
  });

  test('failed messages are not sent as history', () async {
    api.errors.add(ErrorMapper.offline);
    await vm.send('First fails');
    await vm.send('Second works');
    expect(api.calls.last.map((m) => m.text), ['Second works']);
  });

  test('only the last 20 messages are sent', () async {
    for (var i = 0; i < 15; i++) {
      await vm.send('Question $i');
    }
    expect(vm.messages.length, 30);
    final sent = api.calls.last;
    expect(sent.length, ChatViewModel.maxHistory);
    expect(sent.last.text, 'Question 14');
  });

  test('empty, spaces-only and symbols-only input is blocked', () async {
    for (final text in ['', '     ', '!!! ??? ...', String.fromCharCode(0x200B) * 3]) {
      expect(await vm.send(text), isFalse, reason: text);
    }
    expect(api.calls, isEmpty);
    expect(vm.messages, isEmpty);
  });

  test('cannot send twice while waiting for a reply', () async {
    api.gate = Completer<void>();
    final first = vm.send('First');
    await Future<void>.delayed(Duration.zero);
    expect(vm.isWaiting, isTrue);
    expect(vm.canSend, isFalse);
    expect(await vm.send('Second'), isFalse);
    api.gate!.complete();
    await first;
    expect(api.calls.length, 1);
    expect(vm.isWaiting, isFalse);
  });

  test('New chat clears the conversation; a late reply is ignored', () async {
    await vm.send('Hello');
    api.gate = Completer<void>();
    final pending = vm.send('Still waiting');
    await Future<void>.delayed(Duration.zero);
    vm.clear();
    api.gate!.complete();
    await pending;
    expect(vm.messages, isEmpty);
    expect(vm.isWaiting, isFalse);
  });

  test('assistant replies longer than 2000 characters are cut in the history sent', () {
    final long = ChatMessage(
        id: 'a', role: ChatRole.assistant, text: 'x' * 3000, createdAt: DateTime(2026));
    expect((long.toJson(maxChars: 2000)['content'] as String).length, 2000);
  });

  group('ChatStore', () {
    test('one conversation per article, kept while the app is open', () {
      final store = ChatStore(api);
      const a = ChatArticle(title: 'A title', url: 'https://example.com/a');
      expect(identical(store.forArticle(a), store.forArticle(a)), isTrue);
      expect(identical(store.forArticle(a), store.general), isFalse);
    });

    test('logout clears every conversation and the limit state', () async {
      final store = ChatStore(api);
      store.syncUser('user-1');
      api.errors.add(const AppError('limit', kind: ErrorKind.limit));
      await store.general.send('Hello');
      await store.forArticle(const ChatArticle(title: 'A title', url: 'https://x.test/a')).send('About it');
      expect(store.general.isLimited, isTrue);

      store.syncUser(null); // logout
      expect(store.general.messages, isEmpty);
      expect(store.general.isLimited, isFalse);
      expect(store.articleChats, 0);
    });

    test('"Ask Clario about" puts the query in the input and asks to open the tab', () {
      final store = ChatStore(api);
      store.openGeneralWith('cricket');
      expect(store.general.draft, 'cricket');
      expect(store.openGeneralRequests, 1);
      expect(store.general.messages, isEmpty); // not sent automatically
    });
  });
}
