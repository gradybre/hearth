/// The seven-ingredient salad this whole packet was reported from.
///
/// Verbatim from the handoff's own fixture, foods and all, so the screen
/// test, the render gallery and the acceptance suite are all arguing about
/// the same dish rather than three plausible ones.
library;

import 'package:hearth/domain/models/food.dart';
import 'package:hearth/domain/models/macros.dart';
import 'package:hearth/domain/models/recipe.dart';
import 'package:hearth/domain/units/unit.dart';

import 'fixtures.dart';

/// The seven lines, with the foods the screenshot shows linked to them.
Recipe salad() => aRecipe(
  title: 'Chicken salad',
  servings: 2,
  ingredients: <RecipeIngredient>[
    anIngredient(
      'lettuce',
      amount: 2,
      unit: Units.cup,
      prepNote: 'chopped or torn',
      foodId: 'food-lettuce',
      id: 'line-lettuce',
    ),
    anIngredient(
      'cooked chicken breast',
      amount: 3,
      unit: Units.ounce,
      prepNote: 'diced or sliced',
      foodId: 'food-chicken',
      id: 'line-chicken',
    ),
    anIngredient(
      'shredded cheddar cheese',
      amount: 0.25,
      unit: Units.cup,
      foodId: 'food-cheddar',
      id: 'line-cheddar',
    ),
    anIngredient(
      'raisins',
      amount: 2,
      unit: Units.tbsp,
      foodId: 'food-raisins',
      id: 'line-raisins',
    ),
    anIngredient(
      'bacon bits',
      amount: 1,
      unit: Units.tbsp,
      foodId: 'food-bacon',
      id: 'line-bacon',
    ),
    anIngredient(
      'sunflower seeds',
      amount: 1,
      unit: Units.tbsp,
      foodId: 'food-sunflower',
      id: 'line-sunflower',
    ),
    anIngredient(
      'balsamic vinegar',
      amount: 2,
      unit: Units.tbsp,
      foodId: 'food-balsamic',
      id: 'line-balsamic',
    ),
  ],
);

Map<String, Food> saladFoods() => <String, Food>{
  'food-lettuce': aFoodPer100g(
    'Lettuce, iceberg, raw',
    id: 'food-lettuce',
    kcal: 17,
  ),
  'food-chicken': aFoodPer100g(
    'Cooked chicken breast',
    id: 'food-chicken',
    kcal: 165,
  ),
  'food-cheddar': aFood(
    'Shredded Sharp Cheddar Cheese',
    id: 'food-cheddar',
    servingOptions: <ServingOption>[
      aServing(
        amount: 0.25,
        unit: Units.cup,
        macros: const Macros(kcal: 110, proteinG: 7, carbG: 1, fatG: 9),
      ),
    ],
  ),
  'food-raisins': aFoodPer100g('Raisins', id: 'food-raisins', kcal: 300),
  'food-bacon': aFood(
    'bacon bits',
    id: 'food-bacon',
    servingOptions: <ServingOption>[
      aServing(
        amount: 1,
        unit: Units.tbsp,
        macros: const Macros(kcal: 25, proteinG: 3, carbG: 0.5, fatG: 1.5),
      ),
    ],
  ),
  'food-sunflower': aFoodPer100g(
    'Seeds, sunflower seed kernels, dried',
    id: 'food-sunflower',
    kcal: 584,
  ),
  'food-balsamic': aFoodPer100g(
    'Vinegar, balsamic',
    id: 'food-balsamic',
    kcal: 88,
  ),
};

/// A line nothing published covers: parsley by the cup.
///
/// The deliberately unsupported variation the packet asks for. Neither USDA's
/// portion rows nor the curated library says what a cup of parsley weighs,
/// which is what makes it the right dish for exercising the fallback — and
/// for photographing it. Shared with the sweep so the screen test and the
/// accessibility walk are arguing about one dish rather than two.
Recipe herbSalad() => aRecipe(
  title: 'Herb salad',
  servings: 2,
  ingredients: <RecipeIngredient>[
    anIngredient(
      'parsley',
      amount: 2,
      unit: Units.cup,
      foodId: 'food-parsley',
      id: 'line-parsley',
    ),
  ],
);

List<Food> herbSaladFoods() => <Food>[
  aFoodPer100g('Parsley, fresh', id: 'food-parsley', kcal: 36),
];
