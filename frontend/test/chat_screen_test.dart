import 'package:calrio_app/core/constants/app_strings.dart';
import 'package:calrio_app/core/errors/error_mapper.dart';
import 'package:calrio_app/viewmodels/chat_viewmodel.dart';
import 'package:calrio_app/views/screens/chat/chat_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'chat_viewmodel_test.dart' show FakeChatApi;

void main() {
  Future<ChatStore> pump(WidgetTester tester, FakeChatApi api, {double textScale = 1.0}) async {
    final store = ChatStore(api);
    await tester.pumpWidget(
      ChangeNotifierProvider<ChatStore>.value(
        value: store,
        child: MaterialApp(
          home: MediaQuery(
            data: MediaQueryData(size: const Size(390, 800), textScaler: TextScaler.linear(textScale)),
            child: const ChatScreen.general(),
          ),
        ),
      ),
    );
    return store;
  }

  testWidgets('empty state shows the suggestion chips and the note', (tester) async {
    await pump(tester, FakeChatApi());
    for (final s in AppStrings.chatSuggestionsGeneral) {
      expect(find.widgetWithText(ActionChip, s), findsOneWidget);
    }
    expect(find.text(AppStrings.chatDisclaimer), findsOneWidget);
    expect(find.byTooltip(AppStrings.chatSend), findsOneWidget);
  });

  testWidgets('tapping a chip sends it', (tester) async {
    final api = FakeChatApi();
    await pump(tester, api);
    await tester.tap(find.text('Explain inflation simply'));
    await tester.pumpAndSettle();
    expect(api.calls.single.single.text, 'Explain inflation simply');
    expect(find.bySemanticsLabel('${AppStrings.chatYouSaid}: Explain inflation simply'), findsOneWidget);
    expect(find.bySemanticsLabel('${AppStrings.chatClarioSaid}: echo: Explain inflation simply'), findsOneWidget);
  });

  testWidgets('a failed message shows the error and Retry; Retry sends again', (tester) async {
    final api = FakeChatApi()..errors.add(ErrorMapper.offline);
    await pump(tester, api);
    await tester.tap(find.text('What is artificial intelligence?'));
    await tester.pumpAndSettle();
    expect(find.text(ErrorMapper.offline.message), findsOneWidget);
    expect(find.widgetWithText(TextButton, 'Retry'), findsOneWidget);

    await tester.tap(find.widgetWithText(TextButton, 'Retry'));
    await tester.pumpAndSettle();
    expect(api.calls.length, 2);
    expect(find.text('Retry'), findsNothing);
    expect(find.bySemanticsLabel(RegExp('${AppStrings.chatClarioSaid}: echo')), findsOneWidget);
  });

  testWidgets('Send button is disabled when the input is empty', (tester) async {
    await pump(tester, FakeChatApi());
    IconButton send() => tester.widget<IconButton>(
        find.ancestor(of: find.byIcon(Icons.send_rounded), matching: find.byType(IconButton)));
    expect(send().onPressed, isNull);
    await tester.enterText(find.byType(TextField), 'Hello');
    await tester.pump();
    expect(send().onPressed, isNotNull);
  });

  testWidgets('draft from Search is put into the input, not sent', (tester) async {
    final api = FakeChatApi();
    final store = await pump(tester, api);
    store.openGeneralWith('cricket');
    await tester.pumpAndSettle();
    expect(find.widgetWithText(TextField, 'cricket'), findsOneWidget);
    expect(api.calls, isEmpty);
  });

  testWidgets('works at 1.3x text size without overflow', (tester) async {
    final api = FakeChatApi();
    await pump(tester, api, textScale: 1.3);
    await tester.tap(find.text('Explain inflation simply'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
