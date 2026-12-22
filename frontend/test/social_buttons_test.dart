import 'package:calrio_app/views/widgets/social_buttons.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Future<void> pump(WidgetTester tester, {bool loading = false, VoidCallback? onFb}) {
    return tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SizedBox(
          width: 360,
          child: SocialSignInButtons(isLoading: loading, onGoogle: () {}, onFacebook: onFb ?? () {}),
        ),
      ),
    ));
  }

  testWidgets('Google and Facebook buttons have the same size', (tester) async {
    await pump(tester);
    final g = tester.getSize(find.byType(GoogleSignInButton));
    final f = tester.getSize(find.byType(FacebookSignInButton));
    expect(f, g);
    expect(g.height, 48); // design system: 48 px buttons (Step 13)
  });

  testWidgets('texts and accessible labels', (tester) async {
    await pump(tester);
    expect(find.text('Continue with Google'), findsOneWidget);
    expect(find.text('Continue with Facebook'), findsOneWidget);
    expect(find.bySemanticsLabel('Continue with Facebook'), findsOneWidget);
    expect(find.bySemanticsLabel('Continue with Google'), findsOneWidget);
  });

  testWidgets('Facebook button uses Facebook blue #1877F2', (tester) async {
    await pump(tester);
    final button = tester.widget<TextButton>(
      find.descendant(of: find.byType(FacebookSignInButton), matching: find.byType(TextButton)),
    );
    expect(button.style!.backgroundColor!.resolve({}), const Color(0xFF1877F2));
  });

  testWidgets('tap works; disabled while busy (no double taps)', (tester) async {
    var taps = 0;
    await pump(tester, onFb: () => taps++);
    await tester.tap(find.byType(FacebookSignInButton));
    expect(taps, 1);
    await pump(tester, loading: true, onFb: () => taps++);
    await tester.tap(find.byType(FacebookSignInButton), warnIfMissed: false);
    expect(taps, 1);
  });
}
