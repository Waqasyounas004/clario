import 'package:calrio_app/data/models/chat_message.dart';
import 'package:calrio_app/viewmodels/chat_viewmodel.dart';
import 'package:calrio_app/views/screens/chat/chat_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

/// Short answer, so the user's long message stays on screen even on a small phone at 1.3x.
class ShortReplyApi implements ChatApi {
  @override
  Future<ChatReply> chat(List<ChatMessage> messages, {ChatArticle? article}) async =>
      const ChatReply(reply: 'OK.', remainingToday: 39);
}

const longMessage = 'Summarize this in 3 points please, and also tell me what the different sides say about '
    'it, who is involved, where it happened, and why it matters for ordinary people around the world today.';

Future<void> pumpChat(WidgetTester tester, Size size, {double textScale = 1.0}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  final store = ChatStore(ShortReplyApi());
  await tester.pumpWidget(
    ChangeNotifierProvider<ChatStore>.value(
      value: store,
      child: MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: const ChatScreen.general(),
      ),
    ),
  );
  await store.general.send(longMessage);
  await tester.pumpAndSettle();
}

void main() {
  for (final (size, scale) in [
    (const Size(1600, 900), 1.0), // wide desktop
    (const Size(1600, 900), 1.3),
    (const Size(390, 844), 1.0), // phone
    (const Size(390, 844), 1.3),
    (const Size(800, 1000), 1.0), // tablet
  ]) {
    testWidgets('long message wraps inside the bubble: $size @ ${scale}x', (tester) async {
      await pumpChat(tester, size, textScale: scale);
      expect(tester.takeException(), isNull);

      final bubbles = find.byKey(const ValueKey('chat-bubble-user'));
      expect(bubbles, findsOneWidget);
      final bubble = tester.getRect(bubbles);
      final column = tester.getRect(find.byKey(const ValueKey('chat-column')));

      // inside the chat column and the screen
      expect(bubble.left, greaterThanOrEqualTo(column.left));
      expect(bubble.right, lessThanOrEqualTo(column.right + 0.5));
      expect(bubble.right, lessThanOrEqualTo(size.width));
      // max ~70 % of the column and at most 640 px
      expect(bubble.width, lessThanOrEqualTo(column.width * 0.7 + 1));
      expect(bubble.width, lessThanOrEqualTo(640 + 1));
      // the text wraps (several lines) instead of being cut off
      expect(bubble.height, greaterThan(60));
      final text = tester.getRect(find.text(longMessage));
      expect(text.right, lessThanOrEqualTo(bubble.right));
    });
  }

  testWidgets('chat column is centred with a max width on wide screens', (tester) async {
    await pumpChat(tester, const Size(1600, 900));
    final column = tester.getRect(find.byKey(const ValueKey('chat-column')));
    expect(column.width, lessThanOrEqualTo(900));
    expect((column.left - (1600 - column.right)).abs(), lessThan(1)); // centred
  });
}
