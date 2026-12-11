# Review evidence

Baseline: `95a2a6e` (merged main). The only retained workspace additions are this review directory. No application code, schema, credentials, household records or hosted services changed.

## Existing tests

Executed with `flutter test --no-pub`, expanded output and a JSON file reporter. **191 passed, 0 failures, 10 files loaded.** The JSON reporter's final `done` event has `success: true`. This was a targeted test selection, not the full repository suite.

`targeted-tests-summary.json` preserves the suite paths, non-hidden passing test count and final result extracted from that reporter.

```text
test/features/foods/package_editor_test.dart
test/features/foods/package_nutrition_draft_test.dart
test/features/foods/serving_units_test.dart
test/features/recipes/ingredient_capture_test.dart
test/features/recipes/match_resolution_flow_test.dart
test/features/plan/log_raw_units_test.dart
test/features/plan/log_serving_units_test.dart
test/domain/recipes/package_count_units_test.dart
test/domain/recipes/package_nutrition_test.dart
test/domain/recipes/ingredient_matcher_test.dart
```

Three package-editor hit-test warnings were printed. Passing assertions do not make those warnings evidence of reliable native tap reachability. No full-suite coverage claim is made; the repository's suite coverage audit belongs to implementation/shipping.

## Current UI captures

Used the existing real-widget gallery with in-memory synthetic data, not a production household:

```sh
HEARTH_RENDER=1 HEARTH_RENDER_DIR=docs/reviews/2026-12-10-food-creation/current \
  flutter test --no-pub test/render/gallery_test.dart \
  --name 'gallery: (foods|recipes|eat-out-restaurants|eat-out-menu|log-sheet-servings)$'

HEARTH_RENDER=1 HEARTH_RENDER_DIR=docs/reviews/2026-12-10-food-creation/current \
  flutter test --no-pub test/render/package_quantity_render_test.dart \
  test/render/ingredient_match_resolution_render_test.dart \
  --name '^package-editor-phone$|^package-photos-phone$|^ingredient-resolution-phone: review and ingredient capture$'
```

Both runs passed: 5 gallery scenarios and 3 package/ingredient scenarios. Some scenarios capture multiple steps. Existing gallery dates and nutrition are fixture values, not the user's calendar or actual food data.

## Baseline probes

`baseline-probes.dart.txt` preserves the temporary test source. Copy it to `test/food_creation_review_probe_test.dart` to run with its original relative imports, use `HEARTH_RENDER_DIR` as above, then remove that temporary test. `baseline-probes.log` records the successful run.

The three probes assert current undesirable behavior:

1. A valid serving plus an invalid, nonblank second serving passes draft validation and drops the second row during conversion to Food.
2. A cooked-recipe ingredient picker contains the restaurant food in a mixed fixture library.
3. Save on a complete unconfirmed package leaves the editor open with the explanation outside the visible viewport.

These are diagnostic probes, not new regression tests defining acceptable product behavior. The planned fixes should begin with tests of the desired behavior that fail on this baseline.

## Proposed screenshots

`../mockups/manifest.json` records screen IDs, output paths, dimensions, layout checks and representative interactions. Screens are inspectable HTML concepts; full scrolling content is captured at 390 logical pixels wide and 2× resolution. Extra images show desktop, dark appearance and narrow enlarged-text layout. The mockup font subsets are embedded from the repository's Fraunces and Source Sans 3 assets; their original license notices remain in `assets/fonts`.

The capture script is `render_mockups.cjs`. It requires Node and Playwright with Chromium installed. Run with Playwright available on Node's module path:

```sh
node docs/reviews/2026-12-10-food-creation/evidence/render_mockups.cjs
```

The metadata revision uses the visualization host's Lucide icons with visible text labels. For offline screenshots, the script injects the locally bundled Lucide runtime; `HEARTH_REVIEW_LUCIDE` can override its filesystem path. The mockup does not load an icon library from a network source. Application implementation should use equivalent existing Flutter icons.

`build_gallery.py` regenerates the screenshot overview, contact sheets and gallery after the screen captures. It requires Pillow and uses the repository font assets:

```sh
python3 docs/reviews/2026-12-10-food-creation/evidence/build_gallery.py
```

Verified: no JavaScript runtime errors; no horizontal content overflow at the captured phone width or a 320-pixel browser viewport; food creation navigation from log; 1 can = approximately 385 illustrative calories; whole-can detail selection; focus on the invalid field; rejected invalid Save stays on the form; saving without package conversion reaches a label-serving-only review. These checks do not establish Flutter keyboard, screen-reader, camera, sync, network or physical-device behavior.

Nutrition shown in every concept is illustrative. Restaurant figures were not looked up or verified against current menus.
