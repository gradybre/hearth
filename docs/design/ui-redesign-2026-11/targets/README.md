# Acceptance targets — November 2026 redesign

The six phone panels Brendan supplied with the 28 November handoff, kept
at their original size and format. They are the acceptance targets: a
screen is done when its render matches the panel here, not when a widget
test is green.

They are PNG rather than WebP on purpose. The measurement harness
(`test/render/reference_measure_test.dart`) reads colour roles straight
out of these pixels, and a lossy re-encode moves them by more than the
five-level tolerance the handoff sets. No WebP encoder is installed on
this machine either, so the choice was PNG or JPEG.

The uncut C board is not here: its three panels are, and the board is
four times the size of all of them together. The two uncut A and B
boards are the WebP files in the folder above.

| File | Screen |
|---|---|
| `A1-home.png` | Home — masthead, pot, Nutrition, House |
| `A2-today.png` | Today — summary card, Log food, Meals |
| `A3-recipes.png` | Recipes on a phone — photo hero, illustrated rows |
| `C1-log-lunch.png` | The log sheet over Today |
| `C2-week.png` | Week plan in Meals mode |
| `C3-shopping.png` | Shopping list, Remaining |

Desktop is `../desktop-recipes-detail.webp`, which the handoff calls B.
