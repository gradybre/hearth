# Cheddar photo creation walkthrough

These are proposed Hearth screens using manually transcribed information from Brendan’s two attachments. They are not screenshots of implemented Flutter screens or a live OCR run. No food was created and no application code was changed. Reconcile with the current implementation and approved scope before implementing.

## Flow

1. Foods → Add food → Use label photos.
2. Choose the nutrition photo and package-front photo. The screenshot shows both attached, after the system photo picker. The operating system picker is not mocked.
3. Reading is a transient state, not an extra user decision. Cancel should preserve the photos.
4. Review food name, brand, serving, calories, and macros. All extracted values remain editable.
5. The same review screen scrolled lower, showing other nutrients and package information. Household defaults remain unchanged unless explicitly selected.
6. Review the serving and package before confirming save. Package type is populated as Bag, with weight and stated serving count. This step replaces a silent disabled Save button with a clear review action. Missing or conflicting data must produce an inline explanation and focus/scroll to its field; normal label rounding is not an error. A valid food can be saved without enabling an unverified package conversion.
7. Saved food opens on its label serving. Optional logging is available immediately.
8. Optional logging example: half a cup for Today/Lunch. These date, meal, and amount choices are illustrative. Creation alone does not log the food. When creation begins from an existing logging intent, retain that intended date and meal rather than resetting them to Today/Lunch.

The HTML screens are static, scrollable design artifacts; controls are visual examples. PNG screenshots use a 390 × 844 CSS-pixel viewport at 2× resolution. Screens 4 and 5 cover the same scrolling editor. Additional detail rows on the saved and log screens remain scrollable.

## Facts from the photographs

Brand: Kirkland Signature. Food: Shredded sharp cheddar cheese.

Printed serving: 1 oz (28 g / about ¼ cup). Printed servings per container: 40. Front net weight: 1.13 kg (2.5 lb).

Per label serving: 110 calories, protein 7 g, carbohydrate 1 g, fat 9 g. Additional displayed fields: fiber 0 g, sodium 170 mg, cholesterol 25 mg. Other nutrients visible on the source label should be retained where supported; absent extraction must remain unknown rather than defaulting to zero. No barcode, multipack count, shopping URL, or household matching preference was invented.

## Portion calculations and rounding

Use 28 g as the nutrition calculation basis and preserve the printed serving wording. The direct label relationship is about ¼ cup per 28 g. Do not derive density by dividing the rounded package weight by the stated serving count.

| Portion | Weight basis | Calories |
| --- | --- | --- |
| 1 label serving | 28 g | 110 |
| 2 label servings | 56 g | 220 |
| ¼ cup | About 28 g | About 110 |
| ½ cup | About 56 g | About 220 |
| 1 bag using 40 stated servings | Label-count estimate | About 4,400 |

Cups and tablespoons inherit the approximate qualifier. Distinguish weight ounces from fluid ounces. A measured weight ounce is 28.3495 g; the label’s rounded “1 oz (28 g)” does not redefine the standard unit. Do not silently turn a measured ounce into a 28 g quantity. Label serving remains its own named portion.

40 × 28 g = 1,120 g, whereas the front states 1,130 g and 2.5 lb is approximately 1,134 g. These are rounded package statements. Preserve their provenance and show the whole-bag estimate as derived from 40 stated servings; do not promise that every rounded representation produces identical arithmetic. Do not block saving over these normal differences. This is a proposed display/calculation contract to reconcile with the approved package nutrition model, not a claim about the current engine.

## Implementation requirements

Keep preferred display serving separate from the stable nutrition basis. Switching the visible portion must not rewrite stored nutrition or historical logged snapshots. Preserve approximate qualifiers in visible UI, not only accessibility text. Use ordinary weight conversions for grams/ounces/pounds, the reviewed label relationship for volume, and reviewed package data for bag portions. Do not offer unsupported conversions.

Capture photos are shown only within the reading flow; persistent product-photo support is not proposed here. Photos do not set ingredient auto-linking or household defaults. Keep those choices explicit in More options.

Later user decision: apply option 2 (Lora headings/titles and Inter body/UI/data) app-wide under N24 in the second work packet. These previously rendered screenshots still use Fraunces/Source Sans 3 and remain flow/layout references; they are not the selected font reference. Preserve Hearth colors. Use labeled Date and Meal context, with icons and words, rather than comma chains or centered-dot separators. These screens do not change the approved meal-header macro layout. Preserve meal name, kcal/protein/carbs/fat columns, and Add action in their existing arrangement.

## Rendering validation

All eight PNGs were rendered from local HTML and visually inspected. The rendering check checks horizontal overflow and footer placement; it is not a Flutter behavior test or an accessibility certification. See render-checks.json and label-facts.json. Application code remains untouched.
