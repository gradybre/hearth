import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hearth/app/theme/hearth_spacing.dart';
import 'package:hearth/app/theme/hearth_theme.dart';
import 'package:hearth/app/widgets/unreadable_notice.dart';

/// One language for "this could not be read" (review N07).
///
/// Six surfaces had their own version. Four of them printed the raw
/// exception — a sentence for whoever wrote the code, not for whoever is
/// holding the phone — and none of those four offered a way to try again,
/// so the only move left was to quit the app.
///
/// What a reader actually needs is three things: what failed, what it
/// means for what they have written, and a way to ask again. The middle
/// one is the part that is easy to leave out and the part that matters:
/// a failed read looks exactly like a library somebody has emptied, and
/// only the app knows which it is.
void main() {
  Future<void> pump(
    WidgetTester tester,
    Widget notice, {
    double textScale = 1,
  }) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);

    await tester.pumpWidget(
      MaterialApp(
        theme: HearthTheme.light(),
        home: Scaffold(body: Center(child: notice)),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('says what failed, what it means, and offers a retry', (
    WidgetTester tester,
  ) async {
    int retried = 0;
    await pump(
      tester,
      UnreadableNotice(
        what: 'Your food library could not be read.',
        onRetry: () => retried++,
      ),
    );

    expect(find.text('Your food library could not be read.'), findsOneWidget);
    expect(find.textContaining('Nothing has been lost'), findsOneWidget);

    await tester.tap(find.widgetWithText(FilledButton, 'Try again'));
    expect(retried, 1);
  });

  testWidgets('a particular consequence replaces the general one', (
    WidgetTester tester,
  ) async {
    await pump(
      tester,
      UnreadableNotice(
        what: 'Your profile could not be read.',
        reassurance: 'Editing is off until it loads.',
        onRetry: () {},
      ),
    );

    expect(find.text('Editing is off until it loads.'), findsOneWidget);
    expect(find.textContaining('read, not a write'), findsNothing);
  });

  testWidgets('the state is not carried by colour alone', (
    WidgetTester tester,
  ) async {
    // §6.3. The icon has a semantic label and the words say it outright,
    // so the state survives both a screen reader and colour blindness.
    await pump(
      tester,
      UnreadableNotice(what: 'It could not be read.', onRetry: () {}),
    );

    expect(
      tester.widget<Icon>(find.byIcon(Icons.error_outline)).semanticLabel,
      'Could not be read',
    );
    expect(find.textContaining('could not be read'), findsOneWidget);
  });

  testWidgets('the retry is a real target', (WidgetTester tester) async {
    await pump(
      tester,
      UnreadableNotice(what: 'It could not be read.', onRetry: () {}),
    );

    final Size button = tester.getSize(
      find.widgetWithText(FilledButton, 'Try again'),
    );
    expect(button.height, greaterThanOrEqualTo(HearthTouch.minTarget));
  });

  testWidgets('and survives three times the text on a small phone', (
    WidgetTester tester,
  ) async {
    await pump(
      tester,
      UnreadableNotice(
        what: 'Your recipe library could not be read.',
        onRetry: () {},
      ),
      textScale: 3,
    );

    expect(tester.takeException(), isNull);
    expect(find.widgetWithText(FilledButton, 'Try again'), findsOneWidget);
  });

  testWidgets('the compact form keeps all three parts', (
    WidgetTester tester,
  ) async {
    // Inline in a sheet, where a full-screen notice would not fit — but
    // dropping the reassurance or the retry to save room would drop the
    // reason it exists.
    await pump(
      tester,
      UnreadableNotice(
        what: 'Your saved weeks could not be read.',
        onRetry: () {},
        compact: true,
      ),
    );

    expect(find.text('Your saved weeks could not be read.'), findsOneWidget);
    expect(find.textContaining('Nothing has been lost'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Try again'), findsOneWidget);
  });
}
