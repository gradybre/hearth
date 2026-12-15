-- Which record in an outside catalogue a food came from (packet §1).
--
-- A food saved from a USDA search keeps its macros and loses every trace of
-- where they came from: the match arrives keyed `usda:169248`, the save mints
-- a fresh UUID, and the FDC id is gone. That is fine until something needs to
-- ask USDA a second question — "what does a cup of this weigh?" — and finds
-- it has no way to name the food it is asking about. Matching by display name
-- is not an answer; two records can read the same and mean different foods.
--
-- A locator, in the same shape the measurement tables use: `fdc:169248`,
-- `off:<barcode>`. Nullable, because every food saved before today has no
-- answer and inventing one would be worse than the absence — those are the
-- foods the packet says may be relinked by hand against a verified reference.
--
-- Additive and nullable, so an older build that has never heard of the column
-- keeps writing rows without it and keeps reading rows that have it
-- (CLAUDE.md rule 9).
alter table public.foods
  add column if not exists external_ref text;

comment on column public.foods.external_ref is
  'Locator in the source catalogue — fdc:<id>, off:<barcode>. Null for a food '
  'entered by hand or saved before this column existed.';

-- Rule 8, the expensive half: a column the phone writes and `upsert_food` has
-- never heard of is a column every sync silently discards. Three features
-- were broken that way once, with every local check green. The function is
-- replaced here in the same migration that adds the column.

create or replace function public.upsert_food(p_food jsonb)
returns void
language plpgsql
set search_path = ''
as $$
declare
  v_food_id uuid := (p_food ->> 'id')::uuid;
  v_is_modifier boolean :=
    coalesce((p_food ->> 'is_modifier')::boolean, false);
begin
  -- Before the upsert, deliberately. See the note above.
  delete from public.food_serving_options where food_id = v_food_id;

  insert into public.foods (
    id, household_id, name, brand, store_tag, barcode, grams_per_millilitre,
    external_ref,
    source, macros_overridden, is_default, is_zero_calorie, is_modifier,
    is_deleted,
    walmart_item_id, pack_canonical, pack_kind, pack_unit,
    menu_group, menu_order,
    updated_at
  )
  values (
    v_food_id,
    (p_food ->> 'household_id')::uuid,
    p_food ->> 'name',
    p_food ->> 'brand',
    p_food ->> 'store_tag',
    p_food ->> 'barcode',
    (p_food ->> 'grams_per_millilitre')::numeric,
    p_food ->> 'external_ref',
    coalesce(p_food ->> 'source', 'manual'),
    coalesce((p_food ->> 'macros_overridden')::boolean, false),
    coalesce((p_food ->> 'is_default')::boolean, false),
    coalesce((p_food ->> 'is_zero_calorie')::boolean, false),
    v_is_modifier,
    coalesce((p_food ->> 'is_deleted')::boolean, false),
    p_food ->> 'walmart_item_id',
    (p_food ->> 'pack_canonical')::numeric,
    p_food ->> 'pack_kind',
    p_food ->> 'pack_unit',
    p_food ->> 'menu_group',
    (p_food ->> 'menu_order')::integer,
    coalesce((p_food ->> 'updated_at')::timestamptz, now())
  )
  on conflict (id) do update set
    household_id         = excluded.household_id,
    name                 = excluded.name,
    brand                = excluded.brand,
    store_tag            = excluded.store_tag,
    barcode              = excluded.barcode,
    external_ref         = excluded.external_ref,
    grams_per_millilitre = excluded.grams_per_millilitre,
    source               = excluded.source,
    macros_overridden    = excluded.macros_overridden,
    is_default           = excluded.is_default,
    is_zero_calorie      = excluded.is_zero_calorie,
    is_modifier          = excluded.is_modifier,
    is_deleted           = excluded.is_deleted,
    walmart_item_id      = excluded.walmart_item_id,
    pack_canonical       = excluded.pack_canonical,
    pack_kind            = excluded.pack_kind,
    pack_unit            = excluded.pack_unit,
    menu_group           = excluded.menu_group,
    menu_order           = excluded.menu_order,
    updated_at           = excluded.updated_at;

  insert into public.food_serving_options (
    id, food_id, label, amount_canonical, amount_kind, amount_unit,
    kcal, protein_g, carb_g, fat_g,
    fiber_g, sodium_mg, cholesterol_mg,
    is_modifier, sort_order
  )
  select
    (o ->> 'id')::uuid, v_food_id, o ->> 'label',
    (o ->> 'amount_canonical')::numeric, o ->> 'amount_kind',
    o ->> 'amount_unit',
    coalesce((o ->> 'kcal')::numeric, 0),
    coalesce((o ->> 'protein_g')::numeric, 0),
    coalesce((o ->> 'carb_g')::numeric, 0),
    coalesce((o ->> 'fat_g')::numeric, 0),
    -- Deliberately no `coalesce`. A serving whose payload is silent about
    -- fibre is silent, not zero, and this is the line where that would be
    -- lost for good.
    (o ->> 'fiber_g')::numeric,
    (o ->> 'sodium_mg')::numeric,
    (o ->> 'cholesterol_mg')::numeric,
    -- From the food, never from the serving. The column exists to carry the
    -- food's answer to a place a check constraint can see it, and a payload
    -- that disagreed would be refused by the composite foreign key anyway.
    v_is_modifier,
    coalesce((o ->> 'sort_order')::integer, 0)
  from jsonb_array_elements(
    coalesce(p_food -> 'serving_options', '[]'::jsonb)
  ) as o;
end;
$$;
