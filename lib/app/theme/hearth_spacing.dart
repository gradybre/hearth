/// Spacing, radius, and touch-target tokens.
///
/// One 4pt grid so density stays consistent between a phone logging screen and
/// a desktop planning view.
abstract final class HearthSpacing {
  static const double xxs = 2;
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 24;
  static const double xxl = 32;
  static const double xxxl = 48;

  /// Page gutter on a phone.
  static const double gutterCompact = 16;

  /// Page gutter on a desktop window.
  static const double gutterExpanded = 24;
}

/// Corner radii. Gentle rounding, never pill-shaped — soft and tactile rather
/// than bubbly (spec §6.1).
abstract final class HearthRadius {
  static const double sm = 6;
  static const double md = 10;
  static const double lg = 14;
  static const double xl = 20;
}

/// How wide a column of content is allowed to get.
///
/// A window is as wide as somebody dragged it; a line of text is not. The
/// recipe list on a 1280pt desktop laid a short title at one end of a
/// thousand-point row and a heart at the other, which is not a row anybody
/// reads across (review §6.2.7).
abstract final class HearthLayout {
  /// A list of rows: a title, some metadata, an action at the end.
  ///
  /// Wider than [launcherWidth] on purpose: a row carries its meaning left to
  /// right and wants the room, while a stack of cards does not. Narrow enough
  /// that the eye does not have to travel to find the end of a row.
  static const double readingWidth = 820;

  /// The home screen's column of cards.
  ///
  /// Narrower than [readingWidth], and deliberately: a single card stretched
  /// across a Mac reads as a stray banner, and a launcher is a page rather
  /// than a list. Here beside its sibling so the two numbers are one
  /// decision — `HomeScreen` held its own copy, which is how a pair of
  /// widths becomes a pair of unrelated widths.
  static const double launcherWidth = 640;

  /// Content width at or above which a list and the thing it opens sit side
  /// by side instead of one pushing over the other.
  ///
  /// Measured on the space the section actually has, not on the window: the
  /// sidebar takes 208 points and a divider, so a 1280pt desktop leaves
  /// about 1070 here. The sidebar's own breakpoint cannot be reused — at 840
  /// of window there are barely 630 points of content, which is one reading
  /// column and not two.
  ///
  /// Below this the list keeps the whole width and opening a recipe pushes,
  /// which is the right answer on a phone and on a half-screen window.
  static const double detailPaneBreakpoint = 1000;

  /// The list column beside a detail pane, as a share of the window.
  ///
  /// Measured off board B, where the three panes divide 1536 points at
  /// 222 / 494 / 820 — 14.5%, 32.2% and 53.4%. It used to be a flat 400,
  /// on the reasoning that the list is the same list at every size and a
  /// column that grew would push titles away from their thumbnails. True
  /// at 1280, where 400 and the board's 412 are within a row's padding of
  /// each other, and wrong everywhere else: at 1920 a fixed pair hands
  /// every extra point to the reader and the proportions drift away from
  /// the picture.
  ///
  /// Clamped at both ends, because a share is not a layout on its own. The
  /// floor is the narrowest column that still fits a 72pt drawing, a title
  /// that wraps once and a heart; the ceiling stops a very wide window
  /// turning the list into the main event.
  static const double listColumnShare = 0.322;
  static const double listColumnMin = 360;
  static const double listColumnMax = 600;

  /// The navigation sidebar's share, by the same measurement: 14.5%.
  static const double sidebarShare = 0.145;
  static const double sidebarMin = 180;
  static const double sidebarMax = 320;

  /// What the list column should be in a window this wide.
  static double listColumn(double windowWidth) =>
      (windowWidth * listColumnShare).clamp(listColumnMin, listColumnMax);

  /// What the sidebar should be in a window this wide.
  static double sidebar(double windowWidth) =>
      (windowWidth * sidebarShare).clamp(sidebarMin, sidebarMax);
}

/// Minimum interactive sizes.
abstract final class HearthTouch {
  /// Apple's and Material's shared floor.
  static const double minTarget = 44;

  /// Android's floor, which is the higher of the two.
  ///
  /// The §6.3 sweep checks both guidelines, so a control built to 44 and not
  /// padded by Material fails one of them. Material's own widgets pad to 48
  /// on their own; anything hand-built has to say so.
  static const double androidTarget = 48;

  /// Cook-along and logging are used at arm's length with messy hands, so
  /// their controls get a deliberately larger target (spec §5.2, §5.6).
  static const double kitchenTarget = 60;
}
