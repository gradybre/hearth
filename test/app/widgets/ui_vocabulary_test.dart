import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hearth/app/theme/hearth_theme.dart';
import 'package:hearth/app/widgets/amount_action.dart';
import 'package:hearth/app/widgets/context_strip.dart';
import 'package:hearth/app/widgets/error_summary.dart';
import 'package:hearth/app/widgets/fact_pair.dart';
import 'package:hearth/app/widgets/form_section.dart';
import 'package:hearth/app/widgets/identity_line.dart';
import 'package:hearth/app/widgets/labelled_field.dart';
import 'package:hearth/app/widgets/nutrition_line.dart';
import 'package:hearth/app/widgets/status_badge.dart';
import 'package:hearth/domain/format/nutrition_qualification.dart';

/// The shared vocabulary the food and recipe redesign is written in.
///
/// These widgets exist because the same seven patterns were being hand-rolled
/// per screen, and the hand-rolled copies disagreed — one labelled field grew
/// an error message and its twin in the recipe editor did not. The rules each
/// one carries are small, easy to lose in a later refactor, and expensive when
/// lost, so each is pinned here: a calorie figure that cannot be separated
/// from its basis, a status that is never colour alone, a context strip that
/// never joins its facts into a string, and rows that stack rather than
/// shrink once the type grows.
Future<void> pumpVocabulary(
  WidgetTester tester,
  Widget child, {
  double textScale = 1.0,
  Brightness brightness = Brightness.light,
  Size size = const Size(390, 844),
}) async {
  tester.view.physicalSize = size * tester.view.devicePixelRatio;
  addTearDown(tester.view.resetPhysicalSize);

  await tester.pumpWidget(
    MaterialApp(
      theme: brightness == Brightness.light
          ? HearthTheme.light()
          : HearthTheme.dark(),
      home: Builder(
        builder: (BuildContext context) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: Scaffold(
            body: SingleChildScrollView(
              child: Padding(padding: const EdgeInsets.all(16), child: child),
            ),
          ),
        ),
      ),
    ),
  );
}

/// The accessible sentence for the node that owns [finder]'s label.
String spokenAt(WidgetTester tester, Finder finder) =>
    tester.getSemantics(finder).label;

void main() {
  group('LabelledField', () {
    testWidgets('names its field and prints the correction beside it', (
      WidgetTester tester,
    ) async {
      await pumpVocabulary(
        tester,
        LabelledField(
          label: 'Serving amount',
          value: '0',
          errorText: 'Enter an amount, such as ½.',
          onChanged: (_) {},
        ),
      );

      expect(find.text('Serving amount'), findsOneWidget);
      expect(find.text('Enter an amount, such as ½.'), findsOneWidget);
    });

    testWidgets('shows helper text only while there is no error', (
      WidgetTester tester,
    ) async {
      await pumpVocabulary(
        tester,
        LabelledField(
          label: 'Brand',
          value: '',
          helperText: 'Optional.',
          onChanged: (_) {},
        ),
      );
      expect(find.text('Optional.'), findsOneWidget);

      await pumpVocabulary(
        tester,
        LabelledField(
          label: 'Brand',
          value: '',
          helperText: 'Optional.',
          errorText: 'Which restaurant?',
          onChanged: (_) {},
        ),
      );
      // The decoration is the claim: guidance is withheld, not merely
      // overdrawn. Material cross-fades the two, so the outgoing helper is
      // still in the tree for the length of the fade — settle first, or this
      // passes and fails by a frame.
      expect(
        tester.widget<TextField>(find.byType(TextField)).decoration!.helperText,
        isNull,
      );
      await tester.pumpAndSettle();
      expect(find.text('Optional.'), findsNothing);
      expect(find.text('Which restaurant?'), findsOneWidget);
    });

    testWidgets('adopts an external value without fighting the cursor', (
      WidgetTester tester,
    ) async {
      await pumpVocabulary(
        tester,
        LabelledField(label: 'Name', value: 'Beans', onChanged: (_) {}),
      );
      expect(find.text('Beans'), findsOneWidget);

      await pumpVocabulary(
        tester,
        LabelledField(label: 'Name', value: 'Black beans', onChanged: (_) {}),
      );
      expect(find.text('Black beans'), findsOneWidget);
    });

    testWidgets('a focus node handed in is the one the form can focus', (
      WidgetTester tester,
    ) async {
      final FocusNode node = FocusNode();
      addTearDown(node.dispose);

      await pumpVocabulary(
        tester,
        LabelledField(
          label: 'Serving amount',
          value: '',
          focusNode: node,
          onChanged: (_) {},
        ),
      );

      node.requestFocus();
      await tester.pump();
      expect(node.hasFocus, isTrue);
    });
  });

  group('ContextStrip', () {
    const List<ContextFact> meal = <ContextFact>[
      ContextFact(
        icon: Icons.calendar_today_outlined,
        label: 'Date',
        value: 'Today',
      ),
      ContextFact(
        icon: Icons.restaurant_outlined,
        label: 'Meal',
        value: 'Lunch',
      ),
    ];

    testWidgets('prints each fact under its own label', (
      WidgetTester tester,
    ) async {
      await pumpVocabulary(tester, const ContextStrip(facts: meal));

      expect(find.text('Date'), findsOneWidget);
      expect(find.text('Today'), findsOneWidget);
      expect(find.text('Meal'), findsOneWidget);
      expect(find.text('Lunch'), findsOneWidget);
    });

    testWidgets('never joins the facts into one string', (
      WidgetTester tester,
    ) async {
      await pumpVocabulary(tester, const ContextStrip(facts: meal));

      // The whole point of the pattern. "Today, lunch" and "Today · Lunch"
      // are both the thing it replaced.
      expect(find.textContaining('Today, '), findsNothing);
      expect(find.textContaining('·'), findsNothing);
      expect(find.textContaining('Today, Lunch'), findsNothing);
    });

    testWidgets('speaks a fact as one thought', (WidgetTester tester) async {
      await pumpVocabulary(tester, const ContextStrip(facts: meal));

      expect(spokenAt(tester, find.text('Today')), 'Date, Today');
      expect(spokenAt(tester, find.text('Lunch')), 'Meal, Lunch');
    });

    testWidgets('two columns at ordinary text, stacked once it grows', (
      WidgetTester tester,
    ) async {
      await pumpVocabulary(tester, const ContextStrip(facts: meal));
      final double sideBySide = tester.getTopLeft(find.text('Lunch')).dy;
      expect(tester.getTopLeft(find.text('Today')).dy, sideBySide);

      await pumpVocabulary(
        tester,
        const ContextStrip(facts: meal),
        textScale: 2.0,
      );
      expect(
        tester.getTopLeft(find.text('Lunch')).dy,
        greaterThan(tester.getTopLeft(find.text('Today')).dy),
      );
    });
  });

  group('FactPair', () {
    testWidgets('a quiet label over the value, spoken together', (
      WidgetTester tester,
    ) async {
      await pumpVocabulary(
        tester,
        const FactPair(label: 'Package', value: '14.5 oz can'),
      );

      expect(find.text('Package'), findsOneWidget);
      expect(
        spokenAt(tester, find.text('14.5 oz can')),
        'Package, 14.5 oz can',
      );
    });

    testWidgets('is a fact, not a control', (WidgetTester tester) async {
      await pumpVocabulary(
        tester,
        const FactPair(label: 'Servings', value: 'About 3½'),
      );

      expect(find.byType(InkWell), findsNothing);
      expect(find.byIcon(Icons.chevron_right), findsNothing);
    });

    testWidgets('a row of pairs stacks rather than shrinks', (
      WidgetTester tester,
    ) async {
      const FactPairRow row = FactPairRow(
        pairs: <FactPair>[
          FactPair(label: 'Package', value: '14.5 oz can'),
          FactPair(label: 'Servings', value: 'About 3½'),
        ],
      );

      await pumpVocabulary(tester, row);
      expect(
        tester.getTopLeft(find.text('About 3½')).dy,
        tester.getTopLeft(find.text('14.5 oz can')).dy,
      );

      await pumpVocabulary(tester, row, textScale: 2.0);
      expect(
        tester.getTopLeft(find.text('About 3½')).dy,
        greaterThan(tester.getTopLeft(find.text('14.5 oz can')).dy),
      );
    });
  });

  group('NutritionLine', () {
    testWidgets('a figure is never drawn without its basis', (
      WidgetTester tester,
    ) async {
      await pumpVocabulary(
        tester,
        const NutritionLine(figure: '110', basis: 'per ½ cup (117 g)'),
      );

      expect(find.text('110'), findsOneWidget);
      expect(find.text('per ½ cup (117 g)'), findsOneWidget);
    });

    testWidgets('speaks the figure, the unit and the basis as one sentence', (
      WidgetTester tester,
    ) async {
      await pumpVocabulary(
        tester,
        const NutritionLine(figure: '110', basis: 'per ½ cup (117 g)'),
      );

      expect(
        spokenAt(tester, find.text('110')),
        '110 calories per ½ cup (117 g).',
      );
    });

    testWidgets('an approximate figure says so when read aloud', (
      WidgetTester tester,
    ) async {
      // This test used to assert 'about ≈385 calories per can.' — the
      // marker read aloud *and* the word for it, because the caller wrote
      // the ≈ into the digits and set the flag separately. The bug was
      // written down here as the expectation (review N03).
      await pumpVocabulary(
        tester,
        const NutritionLine(
          figure: '385',
          basis: 'per can',
          qualification: QualifiedFigure(
            385,
            caveats: <NutritionCaveat>{NutritionCaveat.approximatePackage},
          ),
          emphasis: NutritionEmphasis.row,
        ),
      );

      expect(find.text('≈385'), findsOneWidget, reason: 'the marker is drawn');
      expect(
        spokenAt(tester, find.text('≈385')),
        'about 385 calories per can.',
      );
    });

    testWidgets('and a partial figure is a floor, not a fuzzy number', (
      WidgetTester tester,
    ) async {
      await pumpVocabulary(
        tester,
        const NutritionLine(
          figure: '420',
          basis: 'per serving',
          qualification: QualifiedFigure(
            420,
            caveats: <NutritionCaveat>{NutritionCaveat.partial},
          ),
          emphasis: NutritionEmphasis.row,
        ),
      );

      expect(find.text('420+'), findsOneWidget);
      expect(
        spokenAt(tester, find.text('420+')),
        '420 calories or more per serving.',
      );
    });

    testWidgets('a missing figure is a dash, never a zero', (
      WidgetTester tester,
    ) async {
      await pumpVocabulary(
        tester,
        const NutritionLine(
          figure: '0',
          basis: 'per serving',
          unit: 'fiber',
          qualification: QualifiedFigure.missing(),
          emphasis: NutritionEmphasis.row,
        ),
      );

      expect(find.text('—'), findsOneWidget);
      expect(find.text('0'), findsNothing);
      expect(spokenAt(tester, find.text('—')), 'fiber not known per serving.');
    });

    testWidgets('a row figure sits beside its basis until the type grows', (
      WidgetTester tester,
    ) async {
      const NutritionLine line = NutritionLine(
        figure: '240',
        basis: 'per serving',
        emphasis: NutritionEmphasis.row,
      );

      await pumpVocabulary(tester, line);
      expect(
        tester.getTopLeft(find.text('per serving')).dy,
        lessThan(tester.getBottomLeft(find.text('240')).dy),
      );

      await pumpVocabulary(tester, line, textScale: 2.0);
      expect(
        tester.getTopLeft(find.text('240')).dy,
        greaterThan(tester.getTopLeft(find.text('per serving')).dy),
      );
    });
  });

  group('StatusBadge', () {
    testWidgets('carries an icon beside the words, never colour alone', (
      WidgetTester tester,
    ) async {
      await pumpVocabulary(
        tester,
        const StatusBadge(
          label: 'Partial nutrition',
          tone: StatusTone.attention,
        ),
      );

      expect(find.text('Partial nutrition'), findsOneWidget);
      expect(find.byType(Icon), findsOneWidget);
    });

    testWidgets('the two tones differ by icon, not only by tint', (
      WidgetTester tester,
    ) async {
      await pumpVocabulary(
        tester,
        const StatusBadge(label: 'Conversion reviewed'),
      );
      final IconData neutral = tester.widget<Icon>(find.byType(Icon)).icon!;

      await pumpVocabulary(
        tester,
        const StatusBadge(
          label: 'Partial nutrition',
          tone: StatusTone.attention,
        ),
      );
      final IconData attention = tester.widget<Icon>(find.byType(Icon)).icon!;

      expect(neutral, isNot(attention));
    });

    testWidgets('does not announce itself as a control', (
      WidgetTester tester,
    ) async {
      await pumpVocabulary(tester, const StatusBadge(label: 'Low sodium'));

      expect(find.byType(InkWell), findsNothing);
      expect(
        tester.getSemantics(find.text('Low sodium')).flagsCollection.isButton,
        isFalse,
      );
    });
  });

  group('AmountAction', () {
    testWidgets('puts the words at the start and the amount at the end', (
      WidgetTester tester,
    ) async {
      await pumpVocabulary(
        tester,
        AmountAction(label: 'Log lunch', amount: '545 cal', onPressed: () {}),
      );

      expect(find.text('Log lunch'), findsOneWidget);
      expect(find.text('545 cal'), findsOneWidget);
      // Joined by position, not punctuation.
      expect(find.textContaining('Log lunch ·'), findsNothing);
      expect(find.textContaining('(545 cal)'), findsNothing);
    });

    testWidgets('answers to the words printed on it (WCAG 2.5.3)', (
      WidgetTester tester,
    ) async {
      await pumpVocabulary(
        tester,
        AmountAction(label: 'Log lunch', amount: '545 cal', onPressed: () {}),
      );

      expect(spokenAt(tester, find.text('Log lunch')), startsWith('Log lunch'));
    });

    testWidgets('stacks the amount under the words at large text', (
      WidgetTester tester,
    ) async {
      await pumpVocabulary(
        tester,
        AmountAction(label: 'Log lunch', amount: '545 cal', onPressed: () {}),
        textScale: 2.0,
      );

      expect(
        tester.getTopLeft(find.text('545 cal')).dy,
        greaterThan(tester.getTopLeft(find.text('Log lunch')).dy),
      );
    });

    testWidgets('while saving it says so rather than going quietly dead', (
      WidgetTester tester,
    ) async {
      bool pressed = false;
      await pumpVocabulary(
        tester,
        AmountAction(
          label: 'Save food',
          busy: true,
          onPressed: () => pressed = true,
        ),
      );

      expect(find.text('Saving…'), findsOneWidget);
      await tester.tap(find.byType(FilledButton));
      expect(pressed, isFalse);
    });
  });

  group('FormSection', () {
    testWidgets('a section with no fold is simply open', (
      WidgetTester tester,
    ) async {
      await pumpVocabulary(
        tester,
        const FormSection(
          title: 'Nutrition on the label',
          children: <Widget>[Text('Calories')],
        ),
      );

      expect(find.text('Calories'), findsOneWidget);
      expect(find.byIcon(Icons.expand_more), findsNothing);
    });

    testWidgets('the parent owns the fold, so a save can open it', (
      WidgetTester tester,
    ) async {
      bool? asked;
      await pumpVocabulary(
        tester,
        FormSection(
          title: 'Shopping & matching preferences',
          expanded: false,
          onExpandedChanged: (bool next) => asked = next,
          children: const <Widget>[Text('Use this by default')],
        ),
      );

      expect(find.byIcon(Icons.expand_more), findsOneWidget);
      await tester.tap(find.text('Shopping & matching preferences'));
      expect(asked, isTrue);
    });

    testWidgets('a folded section says what is already inside it', (
      WidgetTester tester,
    ) async {
      await pumpVocabulary(
        tester,
        FormSection(
          title: 'Package & other portions',
          summary: '14.5 oz can · reviewed',
          expanded: false,
          onExpandedChanged: (_) {},
          children: const <Widget>[Text('Package type')],
        ),
      );
      expect(find.text('14.5 oz can · reviewed'), findsOneWidget);

      await pumpVocabulary(
        tester,
        FormSection(
          title: 'Package & other portions',
          summary: '14.5 oz can · reviewed',
          expanded: true,
          onExpandedChanged: (_) {},
          children: const <Widget>[Text('Package type')],
        ),
      );
      expect(find.text('14.5 oz can · reviewed'), findsNothing);
      expect(find.text('Package type'), findsOneWidget);
    });
  });

  group('FormErrorSummary', () {
    FormProblem problem(String field, VoidCallback go) => FormProblem(
      message: 'The $field must be greater than zero.',
      fieldLabel: field,
      goTo: go,
    );

    testWidgets('nothing to say means nothing drawn', (
      WidgetTester tester,
    ) async {
      await pumpVocabulary(
        tester,
        const FormErrorSummary(problems: <FormProblem>[]),
      );
      expect(find.textContaining('Check'), findsNothing);
    });

    testWidgets('counts what needs fixing and names the first field', (
      WidgetTester tester,
    ) async {
      await pumpVocabulary(
        tester,
        FormErrorSummary(
          problems: <FormProblem>[problem('serving amount', () {})],
        ),
      );

      expect(find.text('Check 1 item to save'), findsOneWidget);
      expect(find.text('Go to serving amount'), findsOneWidget);
    });

    testWidgets('several problems, one way in — the first', (
      WidgetTester tester,
    ) async {
      await pumpVocabulary(
        tester,
        FormErrorSummary(
          problems: <FormProblem>[
            problem('serving amount', () {}),
            problem('calories', () {}),
          ],
        ),
      );

      expect(find.text('Check 2 items to save'), findsOneWidget);
      expect(find.text('Go to serving amount'), findsOneWidget);
      expect(find.text('Go to calories'), findsNothing);
    });

    testWidgets('the link goes where it says', (WidgetTester tester) async {
      bool went = false;
      await pumpVocabulary(
        tester,
        FormErrorSummary(
          problems: <FormProblem>[problem('serving amount', () => went = true)],
        ),
      );

      await tester.tap(find.text('Go to serving amount'));
      expect(went, isTrue);
    });

    testWidgets('announces the failure as a live region', (
      WidgetTester tester,
    ) async {
      await pumpVocabulary(
        tester,
        FormErrorSummary(
          problems: <FormProblem>[problem('serving amount', () {})],
        ),
      );

      final node = tester.getSemantics(find.text('Check 1 item to save'));
      expect(node.flagsCollection.isLiveRegion, isTrue);
      expect(node.label, contains('Check 1 item to save'));
      expect(node.label, contains('greater than zero'));
    });
  });

  group('every pattern draws in both themes and at three text sizes', () {
    final Map<String, Widget> vocabulary = <String, Widget>{
      'labelled field': LabelledField(
        label: 'Food name',
        value: 'Black beans',
        onChanged: (_) {},
      ),
      'context strip': const ContextStrip(
        facts: <ContextFact>[
          ContextFact(
            icon: Icons.calendar_today_outlined,
            label: 'Date',
            value: 'Today',
          ),
          ContextFact(
            icon: Icons.restaurant_outlined,
            label: 'Meal',
            value: 'Lunch',
          ),
        ],
      ),
      'identity line': const IdentityLine(
        icon: Icons.storefront_outlined,
        name: 'Chipotle',
      ),
      'fact pair row': const FactPairRow(
        pairs: <FactPair>[
          FactPair(label: 'Package', value: '14.5 oz can'),
          FactPair(label: 'Servings', value: 'About 3½'),
        ],
      ),
      'nutrition line': const NutritionLine(
        figure: '110',
        basis: 'per ½ cup (117 g)',
      ),
      'status badge': const StatusBadge(label: 'Partial nutrition'),
      'amount action': AmountAction(
        label: 'Log lunch',
        amount: '545 cal',
        onPressed: () {},
      ),
      'form section': const FormSection(
        title: 'Nutrition on the label',
        children: <Widget>[Text('Calories')],
      ),
      'error summary': FormErrorSummary(
        problems: <FormProblem>[
          FormProblem(
            message: 'The serving amount must be greater than zero.',
            fieldLabel: 'serving amount',
            goTo: () {},
          ),
        ],
      ),
    };

    for (final MapEntry<String, Widget> entry in vocabulary.entries) {
      for (final Brightness brightness in Brightness.values) {
        for (final double scale in <double>[1.0, 2.0, 3.0]) {
          testWidgets('${entry.key} · ${brightness.name} · ${scale}x', (
            WidgetTester tester,
          ) async {
            // The narrowest phone §6.3 asks for, which is where a row that
            // should have stacked overflows instead.
            await pumpVocabulary(
              tester,
              entry.value,
              brightness: brightness,
              textScale: scale,
              size: const Size(320, 568),
            );
            expect(tester.takeException(), isNull);
          });
        }
      }
    }
  });
}
