import 'package:collection/collection.dart';
import 'package:meta/meta.dart';

import '../models/macros.dart';
import 'cooked_batch.dart';
import 'logged_portion.dart';
import 'nutrient_coverage.dart';

/// The meal slots a day is divided into, in the order they are eaten
/// (spec §5.6).
///
/// Declaration order *is* the display order. Every picker and the day screen
/// iterate `values`, and a saved week orders by `index` — so a slot earlier in
/// the day goes earlier in this list and nothing else needs to know. The
/// ordinal is never stored: both the column and the saved-week JSON hold
/// `name`, which is what lets this list be reordered at all.
enum MealSlot { preworkout, breakfast, lunch, dinner, snack }

/// What a slot is called on screen.
///
/// Here rather than in the screen that happens to draw it: the day screen's
/// headings, the destination picker and anything that names a slot in a
/// sentence must agree, and a private map in one widget is how they stop.
/// Display strings already live in this layer — see `day_format.dart`.
extension MealSlotLabel on MealSlot {
  String get label => switch (this) {
    MealSlot.preworkout => 'Preworkout',
    MealSlot.breakfast => 'Breakfast',
    MealSlot.lunch => 'Lunch',
    MealSlot.dinner => 'Dinner',
    // Plural, because the section holds however many you had.
    MealSlot.snack => 'Snacks',
  };
}

/// What a plan entry points at.
enum PlanRefType { food, recipe }

/// Macros and portion frozen at the moment of logging.
///
/// **This is the mechanism behind "frozen log history" (spec §4).** Once
/// written it is never recomputed: editing or deleting the recipe or food it
/// came from cannot rewrite what you ate last Tuesday. Soft-deleting rather
/// than removing foods keeps the reference resolvable, but the numbers here are
/// the source of truth for history either way.
@immutable
class MacroSnapshot {
  const MacroSnapshot({
    required this.macros,
    required this.servings,
    required this.capturedAt,
    required this.label,
    this.coverage = const NutrientCoverage.notRecorded(),
    this.usesApproximatePackageNutrition = false,
    this.loggedPortion,
    this.cookedBatch,
    this.unreadFields = const <String, Object?>{},
  });

  /// Macros for the portion actually eaten — already multiplied by [servings].
  final Macros macros;

  /// The portion logged, frozen alongside the macros so the history can show
  /// "1.5 servings" even if the recipe's yield later changes.
  final double servings;

  final DateTime capturedAt;

  /// What the food or recipe was called at log time, so a later rename doesn't
  /// make old history unreadable.
  final String label;

  /// How much of [macros]' minor nutrients the numbers actually speak for
  /// (spec §5.6).
  ///
  /// Frozen with everything else, and for the same reason: once a meal is
  /// eaten its ingredients are no longer reachable, so a partial total can
  /// never be re-qualified from today's library. Editing the recipe tomorrow
  /// must not make yesterday's fiber look complete.
  ///
  /// Defaults to [MinorCoverage.notRecorded] so that every snapshot frozen
  /// before this existed says so, rather than claiming a completeness nothing
  /// ever checked.
  final NutrientCoverage coverage;

  /// Whether these macros were reached through a package's 'about N servings'
  /// count rather than an exact one (spec R10, R12).
  ///
  /// Frozen with everything else, and for the same reason: the relationship
  /// it came from can be corrected, re-reviewed or removed tomorrow, and none
  /// of that may change what a meal eaten last Tuesday says about itself.
  ///
  /// Defaults to false so that every snapshot frozen before this existed reads
  /// as making no approximate claim — which is exactly what it made.
  final bool usesApproximatePackageNutrition;

  /// Optional evidence of the amount actually entered. Always check
  /// [usableLoggedPortion] before displaying or converting it: an older
  /// client can preserve this object while changing the snapshot's count.
  final LoggedPortion? loggedPortion;

  LoggedPortion? get usableLoggedPortion =>
      loggedPortion?.matchesServings(servings) == true ? loggedPortion : null;

  /// The measured pot this portion was a share of, when one was weighed
  /// (review N12).
  ///
  /// Frozen here with everything else, and for the same reason: the recipe's
  /// yield can be rescaled tomorrow and this batch still weighed what it
  /// weighed. Null is the ordinary state and means servings were entered
  /// directly — which is every meal logged before this existed, and still the
  /// default when nobody weighed the pot.
  final CookedBatch? cookedBatch;

  /// The basis only when it still explains the stored count.
  ///
  /// Check this before showing or converting it, exactly as
  /// [usableLoggedPortion] requires: an older client can correct the portion
  /// while preserving this object, and a pot that no longer accounts for the
  /// count is not evidence of it.
  CookedBatch? get usableCookedBatch =>
      cookedBatch?.matchesServings(servings) == true ? cookedBatch : null;

  /// Keys this version does not understand, carried so it cannot destroy them.
  ///
  /// A snapshot is frozen history, and a *newer* client may have written
  /// fields this one has never heard of. Sync and export pass the stored JSON
  /// across verbatim, but a local edit — changing a portion, dragging a meal
  /// to another slot — reads the row into this object and writes it back out.
  /// Without somewhere to put them, that round trip would silently delete
  /// another version's record of what was eaten, permanently and for both
  /// people (§4).
  ///
  /// Deliberately opaque: this version does not interpret them, it only
  /// promises not to lose them.
  final Map<String, Object?> unreadFields;

  @override
  bool operator ==(Object other) =>
      other is MacroSnapshot &&
      other.macros == macros &&
      other.servings == servings &&
      other.coverage == coverage &&
      other.usesApproximatePackageNutrition ==
          usesApproximatePackageNutrition &&
      other.loggedPortion == loggedPortion &&
      other.cookedBatch == cookedBatch &&
      // In the comparison because a round-trip test written as
      // `roundTrip(x) == x` is the natural way to guard this, and without it
      // that test passes while the fields are being lost.
      const DeepCollectionEquality().equals(other.unreadFields, unreadFields) &&
      other.capturedAt == capturedAt &&
      other.label == label;

  @override
  int get hashCode => Object.hash(
    macros,
    servings,
    coverage,
    usesApproximatePackageNutrition,
    loggedPortion,
    const DeepCollectionEquality().hash(unreadFields),
    capturedAt,
    label,
  );

  @override
  String toString() => 'MacroSnapshot($label, ${servings}x, $macros)';
}

/// One food or recipe placed in a meal slot on a day (spec §4).
///
/// A single entry carries both states: [isPlanned] for "this is the plan" and
/// [isLogged] for "this is what happened". Confirming a planned item as eaten
/// is one tap (spec §5.6).
@immutable
class MealPlanEntry {
  const MealPlanEntry({
    required this.id,
    required this.dayId,
    required this.slot,
    required this.refType,
    required this.refId,
    required this.servings,
    this.rawSlot,
    this.servingOptionId,
    this.isPlanned = true,
    this.isLogged = false,
    this.loggedAt,
    this.macroSnapshot,
  });

  final String id;
  final String dayId;
  final MealSlot slot;

  /// The stored slot name when this build could not read it (non-negotiable 9).
  ///
  /// Null is the ordinary state and means [slot] is the whole truth. A value
  /// means the row named a slot this build has never heard of — a newer one
  /// added it — so [slot] is a *display* fallback and this is what the record
  /// actually says. Writes emit this in preference to [slot], because the two
  /// phones update at different moments and an older build re-filing the meal
  /// under its own guess would destroy the real slot for both people, on the
  /// server, for good. The same reasoning as `MacroSnapshot.unreadFields`,
  /// applied to a column instead of to JSON.
  ///
  /// An explicit move — [copyWith] with a slot, or [filedUnder] — clears it.
  /// Someone dragging the meal into lunch means it; this is a record of
  /// something unread, not a lock.
  final String? rawSlot;
  final PlanRefType refType;
  final String refId;

  /// The portion. Independent per person — no shared portion maths (spec §5.6).
  final double servings;

  /// Which of the food's servings [servings] counts, when it is not the
  /// food's first one (spec R12).
  ///
  /// Null is the ordinary state and means exactly what it always meant: a
  /// count of [Food.defaultServing]. A non-null id names one serving row, and
  /// is always resolved by id rather than by position — a package-derived
  /// amount is six of the row the label was reviewed against, and reading
  /// that count against whichever row happens to be listed first is how a
  /// planned 30 oz reopened at twice its calories.
  ///
  /// A row that has since been removed leaves a *planned* entry uncostable
  /// rather than silently re-costed. A logged one answers from its snapshot
  /// and is unaffected either way (spec §4).
  final String? servingOptionId;

  final bool isPlanned;
  final bool isLogged;
  final DateTime? loggedAt;

  /// Captured when logged; corrections retain its basis. Null while planned.
  final MacroSnapshot? macroSnapshot;

  /// Marks this entry eaten, freezing [liveMacros] at the given portion.
  ///
  /// [liveMacros] is the macros for a *single* serving as they stand right
  /// now; they are scaled by the portion and then frozen. A correction of an
  /// already logged entry instead scales its saved nutrition and preserves
  /// its original name, qualifications and capture time.
  MealPlanEntry log({
    required Macros liveMacros,
    required DateTime at,
    required String label,
    double? portion,
    required NutrientCoverage coverage,
    // Optional, and null means 'keep what was already frozen' — the same
    // shape `unreadFields` uses. Correcting a portion on an already-logged
    // meal must not quietly drop the qualifier the meal was recorded with,
    // and a caller that has nothing new to say should not have to restate it.
    bool? usesApproximatePackage,
    LoggedPortion? loggedPortion,
    // The measured pot, when this portion was weighed out of one (N12).
    // Optional for the same reason as the two above: a caller correcting a
    // portion has nothing new to say about the batch, and must not have to
    // restate it to avoid losing it.
    CookedBatch? cookedBatch,
  }) {
    final double logged = portion ?? servings;
    final MacroSnapshot? previous = isLogged ? macroSnapshot : null;
    final double frozenCount = previous != null && previous.servings > 0
        ? previous.servings
        : servings;
    final LoggedPortion? savedBasis = previous?.usableLoggedPortion;
    LoggedPortion? evidence = loggedPortion;
    CookedBatch? batch = cookedBatch;
    Map<String, Object?> unread =
        previous?.unreadFields ?? const <String, Object?>{};
    if (previous != null) {
      // A known correction can change the entered amount/unit, never the
      // frozen conversion definition. Legacy or stale evidence cannot be
      // upgraded by consulting today's food; keep it opaque for fallback.
      final LoggedPortion? entered = loggedPortion == null
          ? null
          : savedBasis?.corrected(
              amount: loggedPortion.enteredAmount,
              unit: loggedPortion.enteredUnit,
            );
      evidence = entered?.matchesServings(logged) == true
          ? entered
          : savedBasis?.withServings(logged);
      // The pot is a measurement, and a corrected count means the share of
      // it was different from what was entered. Rather than deriving a gram
      // figure nobody weighed, the record is kept as invalidated evidence —
      // the same answer, by the same mechanism, that a stale portion receipt
      // gets just below.
      final CookedBatch? savedBatch = previous.usableCookedBatch;
      batch = cookedBatch ?? savedBatch;
      if (batch != null && !batch.matchesServings(logged)) {
        unread = <String, Object?>{
          ...unread,
          'cooked_batch': <String, Object?>{
            ...batch.toJson(),
            'invalidated': true,
          },
        };
        batch = null;
      }
      if (savedBatch == null && previous.cookedBatch != null) {
        unread = <String, Object?>{
          ...unread,
          'cooked_batch': <String, Object?>{
            ...previous.cookedBatch!.toJson(),
            'invalidated': true,
          },
        };
      }
      if (savedBasis == null && previous.loggedPortion != null) {
        // Preserve the old receipt, but never revive it if a generic
        // correction happens to land on the same count it once described.
        unread = <String, Object?>{
          ...unread,
          'logged_portion': <String, Object?>{
            ...previous.loggedPortion!.toJson(),
            'invalidated': true,
          },
        };
      }
    }
    return MealPlanEntry(
      id: id,
      dayId: dayId,
      slot: slot,
      // Logging a meal does not move it, so an unread slot survives being
      // eaten — on the very build that cannot read it.
      rawSlot: rawSlot,
      refType: refType,
      refId: refId,
      servings: logged,
      // Carried, never recomputed: the count and the row it counts only mean
      // anything together.
      servingOptionId: servingOptionId,
      isPlanned: isPlanned,
      isLogged: true,
      loggedAt: previous == null ? at : loggedAt ?? at,
      macroSnapshot: MacroSnapshot(
        macros: previous == null
            ? liveMacros.scaledBy(logged)
            : frozenCount.isFinite && frozenCount > 0
            ? previous.macros.scaledBy(logged / frozenCount)
            : previous.macros,
        servings: logged,
        capturedAt: previous?.capturedAt ?? at,
        label: previous?.label ?? label,
        loggedPortion: evidence,
        cookedBatch: batch,
        // Required, not defaulted. Defaulting to `ofOne(liveMacros)` looked
        // harmless and was the whole bug wearing a hat: a recipe's summed
        // total is non-null whenever *any* ingredient stated the nutrient, so
        // `ofOne` answered "complete" for precisely the partial recipe this
        // exists to qualify — and froze that claim into history, which is
        // worse than the absent key it replaced. Making it required means a
        // caller that has not thought about coverage cannot compile.
        //
        // Scaling a portion cannot change what was known: half a recipe whose
        // fiber was partial is still partial.
        coverage: previous?.coverage ?? coverage,
        // Scaling a portion cannot make an approximate basis exact, so this
        // survives a correction untouched.
        usesApproximatePackageNutrition:
            previous?.usesApproximatePackageNutrition ??
            usesApproximatePackage ??
            false,
        // Carried across a re-log. Editing a portion on an already-logged meal
        // comes through here, and that is exactly the local edit `unreadFields`
        // exists to survive — dropping them would delete a newer client's
        // record of the same meal, for both people (§4).
        unreadFields: unread,
      ),
    );
  }

  /// Puts this entry back to merely planned.
  ///
  /// The snapshot goes with it. §4 freezes a snapshot so that *editing a
  /// recipe* can never rewrite a past day — it does not freeze the day
  /// against its owner, and someone saying "I did not eat that after all" is
  /// the owner correcting their own record. Leaving the numbers behind would
  /// keep a meal in the day's history that the day no longer claims happened.
  MealPlanEntry unlog() => MealPlanEntry(
    id: id,
    dayId: dayId,
    slot: slot,
    rawSlot: rawSlot,
    refType: refType,
    refId: refId,
    servings: servings,
    servingOptionId: servingOptionId,
    // Unlogging a thing that was never planned still leaves it on the day —
    // it is on the plate list either way, and losing the row entirely is
    // what the delete gesture is for.
    isPlanned: true,
    loggedAt: null,
    macroSnapshot: null,
  );

  /// The macros this entry contributes to a day.
  ///
  /// A logged entry always answers from its snapshot — never from the current
  /// state of the recipe or food. A merely-planned entry has to be costed
  /// live, which is why [plannedMacros] must be supplied for it.
  Macros contribution({Macros? plannedMacros}) {
    final MacroSnapshot? snapshot = macroSnapshot;
    // Zero is the additive placeholder, not a claim about intake. Summary
    // callers carry missing saved history separately and display unavailable.
    if (isLogged) return snapshot?.macros ?? Macros.zero;
    if (plannedMacros == null) return Macros.zero;
    return plannedMacros.scaledBy(servings);
  }

  MealPlanEntry copyWith({
    double? servings,
    bool? isPlanned,
    MealSlot? slot,
    String? servingOptionId,
    // Explicit, because null already means 'leave it alone' on every other
    // parameter here — and repointing an entry at another food has to be able
    // to say that the row it named is no longer the row it counts.
    bool clearServingOption = false,
  }) => MealPlanEntry(
    id: id,
    dayId: dayId,
    slot: slot ?? this.slot,
    // Cleared only by a slot that differs from the one on screen. Passing
    // the slot it already shows is not a move — see [filedUnder].
    rawSlot: slot == null || slot == this.slot ? rawSlot : null,
    refType: refType,
    refId: refId,
    servings: servings ?? this.servings,
    servingOptionId: clearServingOption
        ? null
        : servingOptionId ?? this.servingOptionId,
    isPlanned: isPlanned ?? this.isPlanned,
    isLogged: isLogged,
    loggedAt: loggedAt,
    // Deliberately carried through untouched: editing a plan entry must
    // never disturb a snapshot that has already been taken.
    macroSnapshot: macroSnapshot,
  );

  /// The same meal, filed under a different day and slot (review N02).
  ///
  /// A named method rather than a wider [copyWith], because moving a record
  /// between days is not an ordinary field edit and should not read like one.
  /// Two things are load-bearing.
  ///
  /// The snapshot survives untouched. That is the entire reason a move exists
  /// rather than a delete and a re-log: re-logging freezes *today's*
  /// definition of the food over what was actually eaten, so correcting a
  /// date would quietly rewrite the nutrition (non-negotiable 3).
  ///
  /// And [loggedAt] moves with the day. An entry filed under Saturday whose
  /// own timestamp says Thursday makes everything that reads one disagree
  /// with everything that reads the other; the caller re-dates it and keeps
  /// the time of day, because the hour a meal was eaten is still true.
  MealPlanEntry filedUnder({
    required String dayId,
    required MealSlot slot,
    required DateTime? loggedAt,
  }) => MealPlanEntry(
    id: id,
    dayId: dayId,
    slot: slot,
    refType: refType,
    refId: refId,
    servings: servings,
    servingOptionId: servingOptionId,
    isPlanned: isPlanned,
    isLogged: isLogged,
    loggedAt: loggedAt,
    macroSnapshot: macroSnapshot,
    // Dropped only when the slot actually changes. [slot] being required
    // here does *not* make it a choice: the move sheet opens on
    // `entry.slot`, which for a row this build could not read is the Snacks
    // fallback rather than anything the person picked. Someone correcting
    // only the date would otherwise file the meal under that guess and
    // destroy the real slot for both phones — the loss [rawSlot] exists to
    // prevent, through the one door still left open to it.
    rawSlot: slot == this.slot ? rawSlot : null,
  );

  @override
  bool operator ==(Object other) => other is MealPlanEntry && other.id == id;

  @override
  int get hashCode => id.hashCode;
}
