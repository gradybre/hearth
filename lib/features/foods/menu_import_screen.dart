import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../app/providers.dart';
import '../../app/theme/hearth_colors.dart';
import '../../app/theme/hearth_spacing.dart';
import '../../app/theme/hearth_theme.dart';
import '../../app/widgets/form_section.dart';
import '../../app/widgets/screen_title.dart';
import '../../data/adapters/menu_reader.dart';
import '../../data/adapters/pdf_pages.dart';
import '../../data/adapters/photo_picker.dart';
import '../../data/adapters/recipe_ai.dart';
import '../../data/repositories/food_repository.dart';
import '../../domain/foods/menu_import.dart';
import '../../domain/foods/menu_reimport.dart';
import '../../domain/foods/pdf_batches.dart';
import '../../domain/foods/restaurant_menu.dart';
import '../../domain/format/quantity_format.dart';
import '../../domain/models/food.dart';
import '../../domain/models/macros.dart';
import '../../domain/planning/day_format.dart';
import '../../domain/units/quantity.dart';

/// Adding a whole restaurant menu by pasting it (spec §5.2).
///
/// The alternative is the food editor thirty times over, which is how a
/// perfectly good feature goes unused.
///
/// **The review is the screen**, not a step after it. What was read is under
/// the box being read from, updating as you paste, so a line the parser could
/// not understand is visible while the text that caused it is still in front
/// of you. That satisfies rule 4 more honestly than a second screen would:
/// nothing is written until Save, and what Save will write is what is on
/// screen.
class MenuImportScreen extends ConsumerStatefulWidget {
  const MenuImportScreen({super.key});

  @override
  ConsumerState<MenuImportScreen> createState() => _MenuImportScreenState();
}

class _MenuImportScreenState extends ConsumerState<MenuImportScreen> {
  final TextEditingController _restaurant = TextEditingController();

  /// Where the numbers came from, and the date printed on them (review N08).
  ///
  /// Both optional, both asked for once. A menu is somebody else's numbers
  /// trusted for months, and what that is worth depends on facts the menu
  /// does not carry — nobody can judge a nutrition sheet without knowing
  /// whose it is and when it was published.
  final TextEditingController _source = TextEditingController();
  DateTime? _documentDate;
  final TextEditingController _pasted = TextEditingController();

  /// One published item, typed rather than pasted (spec §5.2, Q1).
  ///
  /// A household may transcribe a chain's own published figures — a sheet
  /// behind the counter, a single row off a website — and before this the
  /// only way in was to compose the comma-separated line by hand. The fields
  /// write that line into the paste box above, so a typed item is read,
  /// reviewed and saved by exactly the same path as a pasted one: one
  /// parser, one review, one set of rules about what a menu food is.
  bool _typingItem = false;
  final TextEditingController _itemName = TextEditingController();
  final TextEditingController _itemSection = TextEditingController();
  final TextEditingController _itemPortion = TextEditingController();
  final TextEditingController _itemKcal = TextEditingController();
  final TextEditingController _itemProtein = TextEditingController();
  final TextEditingController _itemCarb = TextEditingController();
  final TextEditingController _itemFat = TextEditingController();

  bool _saving = false;
  bool _showErrors = false;

  /// True while a picture is being read. Its own flag rather than sharing
  /// `_saving`: they disable different buttons and one can fail while the
  /// other has not started.
  bool _reading = false;

  /// What the model could not read cleanly, kept where the rows it produced
  /// can be seen beside it. The failure that matters here is silent — a value
  /// taken from the wrong column reads perfectly — so an admission of doubt is
  /// worth more than a clean-looking list.
  List<AiUncertainty> _uncertain = const <AiUncertainty>[];

  String? _readError;

  /// What went wrong on the way to the library, if anything did.
  String? _saveError;

  /// Menu foods this import supersedes, once the review has been seen.
  List<String> _retiring = const <String>[];

  /// The PDF being read, once one has been chosen.
  ///
  /// Held rather than re-picked so a second batch does not send somebody back
  /// to the file dialog to find the same document again.
  PickedPdf? _pdfFile;

  /// Which of its pages have been read, by number.
  ///
  /// A set rather than a count, because a page that would not render is not
  /// read and must come round again — a high-water mark would step over it
  /// and never look back.
  final Set<int> _pagesRead = <int>{};

  /// Pages that rendered on the last attempt and have not been extracted yet.
  ///
  /// The gap between paying for a picture and getting rows back is where F03
  /// lived: treat the first as the second and a failure loses the pages
  /// silently.
  List<int> _pagesRendered = const <int>[];

  /// What the last read of this document actually looked at, and what it
  /// could not. Said afterwards in the same terms it was offered in, because
  /// "read pages 7–12" and "read pages 7, 8, 10 and 11" are different facts
  /// and only one of them is true.
  String? _pagesReadSaid;
  List<int> _pagesFailed = const <int>[];

  @override
  void dispose() {
    _restaurant.dispose();
    _source.dispose();
    _pasted.dispose();
    _itemName.dispose();
    _itemSection.dispose();
    _itemPortion.dispose();
    _itemKcal.dispose();
    _itemProtein.dispose();
    _itemCarb.dispose();
    _itemFat.dispose();
    super.dispose();
  }

  /// Whether the typed item has enough on it to be a menu row.
  ///
  /// A name and calories. Everything else is allowed to be missing, and the
  /// line below leaves the gaps empty rather than writing a zero — a blank
  /// column on a published sheet is a fact nobody recorded, and §5.5 says to
  /// flag that rather than guess it.
  bool get _itemIsUsable =>
      _itemName.text.trim().isNotEmpty && _itemKcal.text.trim().isNotEmpty;

  /// Writes the typed item into the paste box, where it is read and
  /// reviewed with everything else.
  void _addTypedItem() {
    if (!_itemIsUsable) return;
    final String section = _itemSection.text.trim();
    final List<String> row = <String>[
      _itemName.text.trim(),
      _itemPortion.text.trim(),
      _itemKcal.text.trim(),
      _itemProtein.text.trim(),
      _itemCarb.text.trim(),
      _itemFat.text.trim(),
    ];
    // Trailing blanks carry no information, and a line ending in three
    // commas reads as a row somebody half-filled rather than one whose
    // sheet never printed those columns.
    while (row.length > 3 && row.last.isEmpty) {
      row.removeLast();
    }
    final String existing = _pasted.text.trimRight();
    final List<String> lines = <String>[
      if (existing.isNotEmpty) existing,
      // A heading is a line with no numbers on it, which is how the parser
      // already reads a menu's own sections — so a typed section needs no
      // mechanism of its own. Written only when it is not the one the box
      // already ends under.
      if (section.isNotEmpty && !_endsUnderSection(existing, section)) section,
      row.join(', '),
    ];
    setState(() {
      _pasted.text = '${lines.join('\n')}\n';
      _uncertain = const <AiUncertainty>[];
      _itemName.clear();
      _itemPortion.clear();
      _itemKcal.clear();
      _itemProtein.clear();
      _itemCarb.clear();
      _itemFat.clear();
    });
  }

  /// Whether [text] is already under a heading called [section], so a second
  /// item typed into the same section does not repeat it.
  ///
  /// The *last* heading in the box, not the last line: rows typed after a
  /// heading are still under it, which is exactly the case this exists for
  /// — two items entered into one section, one after the other.
  static bool _endsUnderSection(String text, String section) {
    for (final MenuImportLine line in MenuImport.read(text).reversed) {
      if (line.isHeading) {
        return line.name.trim().toLowerCase() == section.toLowerCase();
      }
    }
    return false;
  }

  List<MenuImportLine> get _lines => MenuImport.read(_pasted.text);

  String? get _restaurantError =>
      _restaurant.text.trim().isEmpty ? 'Which restaurant?' : null;

  /// Reads a menu off pictures and puts the result **in the box**.
  ///
  /// Not straight into the library, and not into a list of its own. What the
  /// model produces becomes exactly the text a person would have pasted, and
  /// goes through the same parser and the same live review — so it is
  /// editable before it is saved, and nothing reaches the library along a path
  /// a hand paste could not also take (rule 4).
  Future<void> _read(Future<List<AiImage>> Function() pages) async {
    final MenuReader? reader = ref.read(menuReaderProvider);
    if (reader == null) return;

    setState(() {
      _reading = true;
      _readError = null;
    });
    try {
      final List<AiImage> images = await pages();
      // Backing out of the picker. Not an error, and — the point of doing
      // this here rather than above — not a reason to throw away the review
      // work already on screen: opening a dialog and changing your mind used
      // to clear the doubts belonging to rows still sitting in the box.
      if (images.isEmpty) return;

      final MenuReading reading = await reader.read(images);
      if (!mounted) return;
      setState(() {
        // Added to, not over — the rows and the doubts alike. A guide is read
        // a page at a time and the box keeps every batch, so replacing the
        // doubts with only the newest batch's left page one's flagged values
        // sitting there with nothing marking them. The rows accumulated; the
        // warnings about them did not.
        final String had = _pasted.text.trimRight();
        final String read = MenuImport.write(reading.rows);
        _pasted.text = had.isEmpty ? read : '$had\n$read';
        _uncertain = <AiUncertainty>[..._uncertain, ...reading.uncertain];

        // *Now* those pages are read. Rows came back; this is the first
        // moment the claim is true.
        _pagesRead.addAll(_pagesRendered);
        _pagesRendered = const <int>[];
        if (_pdfFile case final PickedPdf picked) {
          _pagesReadSaid = PdfBatches.describe(
            _pagesRead,
            pageCount: picked.pageCount,
          );
        }
        // Only where the field is still empty: a name already typed is a
        // decision, and a page's own branding is a guess.
        if (_restaurant.text.trim().isEmpty && reading.restaurant != null) {
          _restaurant.text = reading.restaurant!;
        }
      });
    } on RecipeAiException catch (error) {
      if (mounted) setState(() => _readError = error.message);
    } on Object {
      // A file dialog refused a permission, a PDF would not open, a picker
      // threw. None of those are a RecipeAiException, and catching only that
      // left the button snapping back with nothing said.
      if (mounted) {
        setState(() => _readError = 'Could not read that. Try again.');
      }
    } finally {
      if (mounted) {
        setState(() {
          _reading = false;
          // Whatever rendered belonged to *this* attempt. Left standing, a
          // failed PDF read followed by a successful screenshot read would
          // commit the PDF's pages as extracted — pages nothing ever read,
          // never offered again.
          _pagesRendered = const <int>[];
        });
      }
    }
  }

  Future<List<AiImage>> _photos() async {
    final List<PickedPhoto> picked = await ref
        .read(photoPickerProvider)
        .pickMultiple(max: 6);
    return <AiImage>[
      for (final PickedPhoto photo in picked) AiImage.ofPhoto(photo),
    ];
  }

  /// Chooses a PDF and reads its first batch of pages.
  ///
  /// Choosing and reading are two steps because they cost differently:
  /// opening the file to count its pages is free, and every page rendered
  /// after that is an image sent to the model. Knowing the length before
  /// paying for six pages is what lets the screen offer the other twelve
  /// instead of quietly calling six of eighteen "the menu".
  Future<List<AiImage>> _pdf() async {
    final PickedPdf? picked = await ref.read(pdfPagesProvider).pick();
    // Backed out of the dialog. Not an error, and nothing on screen changes.
    if (picked == null) return const <AiImage>[];

    // A document with nothing in it asks for no pages, and a read with no
    // pages in it is indistinguishable from backing out — so the button did
    // nothing at all and said nothing at all, which is the silence this whole
    // change is against, one layer down.
    if (picked.pageCount <= 0) {
      throw const RecipeAiException(
        'That PDF has no pages to read. Try screenshots of it instead.',
        isRetryable: false,
      );
    }

    setState(() {
      _pdfFile = picked;
      _pagesRead.clear();
      _pagesReadSaid = null;
      _pagesFailed = const <int>[];
    });
    return _renderBatch(picked);
  }

  /// Reads the next unread pages of the PDF already chosen.
  Future<List<AiImage>> _nextPdfBatch() {
    final PickedPdf? picked = _pdfFile;
    if (picked == null) return Future<List<AiImage>>.value(const <AiImage>[]);
    return _renderBatch(picked);
  }

  Future<List<AiImage>> _renderBatch(PickedPdf picked) async {
    final List<int> wanted = PdfBatches.next(
      pageCount: picked.pageCount,
      alreadyRead: _pagesRead,
    );
    if (wanted.isEmpty) return const <AiImage>[];

    final RenderedPdf rendered = await ref
        .read(pdfPagesProvider)
        .render(picked, pages: wanted);

    if (mounted) {
      setState(() {
        // Rendered, not read. Coverage used to be committed here — before the
        // model had even been asked — so an extraction that then failed still
        // stepped past those pages, and the screen claimed them while showing
        // the error saying it had not worked. The pages were paid for and
        // gone, with no way back but to pick the file again.
        //
        // What rendered is held aside instead, and becomes coverage in
        // [_read] once rows have actually come back.
        _pagesRendered = rendered.numbers;
        _pagesFailed = rendered.failed;
      });
    }

    // Every page of the batch failed. Silent here, that is indistinguishable
    // from backing out of the dialog — and it is the opposite fact.
    if (rendered.pages.isEmpty) {
      throw RecipeAiException(
        'None of ${PdfBatches.describe(wanted, pageCount: picked.pageCount)} '
        'would render. Try screenshots of those pages instead.',
        isRetryable: false,
      );
    }

    return <AiImage>[
      for (final RenderedPage page in rendered.pages)
        AiImage(bytes: page.bytes, mediaType: 'image/png'),
    ];
  }

  /// The rows this document would write, with the ids the save will use.
  ///
  /// Derived here and handed to the comparison, so what the review promises
  /// and what the save performs cannot come apart.
  List<({String id, String name, String? section, Macros macros})> _incoming(
    String restaurant,
  ) => <({String id, String name, String? section, Macros macros})>[
    for (final MenuImportLine line in _lines)
      if (line.isUsable)
        (
          id: menuFoodId(
            restaurant: restaurant,
            name: line.name,
            portion: QuantityFormat.format(line.portion!),
            section: line.section,
          ),
          name: line.name,
          section: line.section,
          macros: line.macros,
        ),
  ];

  /// What this document would change about a menu already saved (review N08).
  MenuReimport _diff(String restaurant) => MenuReimport.compare(
    incoming: _incoming(restaurant),
    existing: RestaurantMenu.itemsFor(
      restaurant,
      ref.read(foodLibraryProvider).value ?? const <Food>[],
    ),
  );

  Future<void> _save() async {
    final List<MenuImportLine> usable = <MenuImportLine>[
      for (final MenuImportLine line in _lines)
        if (line.isUsable) line,
    ];
    if (usable.isEmpty || _restaurantError != null) {
      setState(() => _showErrors = true);
      return;
    }

    // Cleared here, not only set below: `_save` can be pressed again after a
    // failure, and a retirement list left over from a run whose review was
    // answered differently would retire foods this attempt never asked about.
    _retiring = const <String>[];

    // Review before commit, for what the write leaves behind as well as for
    // what it writes (CLAUDE.md rule 4). A second import of a menu whose
    // portions moved would otherwise quietly give the restaurant two of
    // everything, and nothing on this screen would have said so.
    final MenuReimport diff = _diff(_restaurant.text.trim());
    if (diff.stale.isNotEmpty) {
      final bool? retire = await _confirmReimport(diff);
      if (retire == null) return;
      _retiring = retire ? diff.stale : const <String>[];
    } else {
      _retiring = const <String>[];
    }
    if (!mounted) return;

    setState(() {
      _saving = true;
      _saveError = null;
    });
    int done = 0;
    try {
      final String restaurant = _restaurant.text.trim();
      final FoodRepository repository = ref.read(foodRepositoryProvider);

      for (final MenuImportLine line in usable) {
        final Quantity portion = line.portion!;
        final String id = menuFoodId(
          restaurant: restaurant,
          name: line.name,
          portion: QuantityFormat.format(portion),
          section: line.section,
        );
        await repository.save(
          Food(
            id: id,
            name: line.name,
            brand: restaurant,
            source: FoodSource.restaurant,
            // The minus sign is the declaration (spec §5.2). A row the sheet
            // prints as a deduction is saved as one, which is also what lets
            // the negatives through the hosted checks at all.
            isModifier: line.isModifier,
            menuGroup: line.section,
            menuOrder: line.order,
            servingOptions: <ServingOption>[
              ServingOption(
                // Derived from the food's own id for the same reason the food's
                // is derived: a retry that minted a new one would leave the
                // food carrying two servings of the same portion.
                id: const Uuid().v5(
                  Namespace.url.value,
                  'hearth:menu-serving:$id',
                ),
                label: QuantityFormat.format(portion),
                amount: portion,
                macros: line.macros,
              ),
            ],
          ),
        );
        done++;
      }
      // Retired only after every incoming row is safely in, and only ever a
      // soft delete: a menu food can be on a past log, and an absence cannot
      // travel to the other phone (rule 3).
      //
      // Its own try, because its failure is a different fact. Sharing the one
      // below reported "12 of 12 saved before that stopped, and the rest
      // could not be saved" when every row was in and a *retirement* had
      // failed — which is not true, and tells somebody to retry a save that
      // already worked.
      int retired = 0;
      try {
        for (final String id in _retiring) {
          await repository.delete(id);
          retired++;
        }
      } on Object {
        if (mounted) {
          setState(
            () => _saveError =
                'All $done saved. ${_retiring.length - retired} of '
                '${_retiring.length} could not be taken off the menu — they '
                'are still there, and nothing was lost. Try the import again '
                'to retire them.',
          );
        }
        return;
      }
      // Recorded once every row is in, and only then: provenance for an
      // import that failed would date a menu by a reading that did not
      // happen (review N08).
      await ref
          .read(menuImportRepositoryProvider)
          .record(
            restaurant: restaurant,
            itemCount: done,
            source: _source.text.trim().isEmpty ? null : _source.text.trim(),
            documentDate: _documentDate,
          );
      if (mounted) Navigator.of(context).pop(usable.length);
    } on Object {
      // Said, not swallowed. There was no `catch` here at all: a failure part
      // way through left rows committed, the exception escaping an async
      // `onPressed` where nothing could show it, and the button live again
      // with no clue that half the menu was already in.
      if (mounted) {
        setState(
          () => _saveError = done == 0
              ? 'None of that could be saved. Try again.'
              : '$done of ${usable.length} saved before that stopped, and the '
                    'rest could not be saved. Try again — the ones already in '
                    'will be updated rather than added twice.',
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  /// Asks for the date printed on the document.
  ///
  /// A day rather than a moment: a nutrition sheet is dated, not timestamped.
  /// The range ends today, because a document cannot have been published
  /// tomorrow.
  Future<void> _pickDocumentDate() async {
    final DateTime today = DateTime.now();
    final DateTime? picked = await showDatePicker(
      context: context,
      initialDate: _documentDate ?? today,
      firstDate: DateTime(today.year - 10),
      lastDate: today,
      helpText: 'Date printed on the menu',
    );
    if (picked != null && mounted) setState(() => _documentDate = picked);
  }

  /// Shows what this import leaves behind, and asks (review N08).
  ///
  /// Three answers, and the middle one is the point: save the new rows and
  /// leave the old ones alone. A restaurant that genuinely still serves the
  /// small fries is not a restaurant whose menu was read wrong.
  Future<bool?> _confirmReimport(MenuReimport diff) {
    final HearthColors colors = context.colors;
    return showDialog<bool>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        backgroundColor: colors.surfaceElevated,
        // Title, content and actions in one scroll view: at three times the
        // text a title, a count line, five dish names and three actions are
        // far taller than a phone, and the overflow is the dialog's own
        // column rather than its content box (spec §6.3).
        scrollable: true,
        title: Text(
          'This menu has moved on',
          style: context.text.sectionHeader,
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              <String>[
                if (diff.added > 0) '${diff.added} new',
                if (diff.updated > 0) '${diff.updated} with new numbers',
                if (diff.unchanged > 0) '${diff.unchanged} unchanged',
              ].join(' · '),
              style: context.text.body,
            ),
            const SizedBox(height: HearthSpacing.md),
            Text(
              'Already on this menu and not in what you pasted:',
              style: context.text.body,
            ),
            const SizedBox(height: HearthSpacing.xs),
            for (final MenuLineChange line in <MenuLineChange>[
              ...diff.reportioned,
              ...diff.missing,
            ].take(5))
              Text(
                line.change == MenuChange.reportioned
                    ? '${line.name} — at its old portion'
                    : '${line.name} — not in this document',
                style: context.text.metadata.copyWith(
                  color: colors.textSecondary,
                ),
              ),
            if (diff.stale.length > 5)
              Text(
                'and ${diff.stale.length - 5} more',
                style: context.text.metadata.copyWith(color: colors.textMuted),
              ),
            const SizedBox(height: HearthSpacing.md),
            Text(
              'Retiring them takes them off the menu for future meals. Meals '
              'you have already logged keep their own numbers either way.',
              style: context.text.metadata.copyWith(color: colors.textMuted),
            ),
          ],
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Go back'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Keep them'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text('Retire ${diff.stale.length}'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final HearthColors colors = context.colors;
    final List<MenuImportLine> lines = _lines;
    final int usable = MenuImport.usableIn(lines);
    // A heading is neither added nor unread — it is the shape of the menu.
    final int unreadable = lines
        .where((MenuImportLine l) => !l.isUsable && !l.isHeading)
        .length;
    final double gutter = MediaQuery.sizeOf(context).width >= 840
        ? HearthSpacing.gutterExpanded
        : HearthSpacing.gutterCompact;

    return Scaffold(
      backgroundColor: colors.background,
      appBar: AppBar(
        backgroundColor: colors.surface,
        surfaceTintColor: Colors.transparent,
        title: Text('Restaurant', style: context.text.sectionHeader),
        actions: <Widget>[
          Padding(
            padding: const EdgeInsets.only(right: HearthSpacing.sm),
            child: SizedBox(
              height: HearthTouch.minTarget,
              child: FilledButton(
                onPressed: _saving || usable == 0 ? null : _save,
                child: Text(
                  _saving ? 'Saving…' : 'Save $usable',
                  style: context.text.label,
                ),
              ),
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: EdgeInsets.all(gutter),
          children: <Widget>[
            const ScreenTitle('Add menu information'),
            const SizedBox(height: HearthSpacing.xs),
            // The scope, said where the typing happens (§5.2, Q1). A
            // household may transcribe a published menu item; it still lands
            // in the restaurant's menu and never in the home foods, and this
            // is the only screen where that distinction is being chosen.
            Text(
              'Restaurant foods stay in Restaurant menus.',
              style: context.text.body.copyWith(color: colors.textSecondary),
            ),
            const SizedBox(height: HearthSpacing.lg),
            TextField(
              key: const Key('menu-restaurant'),
              controller: _restaurant,
              textCapitalization: TextCapitalization.words,
              onChanged: (String _) =>
                  setState(() => _uncertain = const <AiUncertainty>[]),
              style: context.text.body,
              decoration: InputDecoration(
                labelText: 'Restaurant',
                hintText: 'Chipotle',
                errorText: _showErrors ? _restaurantError : null,
              ),
            ),
            const SizedBox(height: HearthSpacing.lg),
            if (ref.watch(menuReaderProvider) != null) ...<Widget>[
              Text(
                'Choose a nutrition guide',
                style: context.text.sectionHeader,
              ),
              const SizedBox(height: HearthSpacing.xxs),
              Text(
                'Use a PDF, photo or screenshot.',
                style: context.text.body.copyWith(color: colors.textSecondary),
              ),
              const SizedBox(height: HearthSpacing.sm),
            ],
            Text(
              'One item per line: name, portion, calories, protein, carbs, '
              'fat — then fiber, sodium and cholesterol if the sheet gives '
              'them. Commas, tabs or a couple of spaces all separate, so a '
              'row copied out of a table works as it lands.\n\n'
              'A line with no numbers on it is read as a section — paste the '
              'sheet\'s own headings and the menu keeps its shape.',
              style: context.text.metadata.copyWith(color: colors.textMuted),
            ),
            const SizedBox(height: HearthSpacing.sm),
            // Above the box, because reading a picture is what fills it —
            // offering it underneath would read as something you do after
            // pasting. Hidden rather than disabled without a backend, the way
            // the label reader's buttons are.
            if (ref.watch(menuReaderProvider) != null) ...<Widget>[
              Wrap(
                spacing: HearthSpacing.sm,
                runSpacing: HearthSpacing.sm,
                children: <Widget>[
                  OutlinedButton.icon(
                    onPressed: _reading ? null : () => _read(_photos),
                    icon: const Icon(Icons.photo_library_outlined, size: 18),
                    label: Text(
                      _reading ? 'Reading…' : 'Read from screenshots',
                    ),
                  ),
                  if (ref.watch(pdfPagesProvider).isSupported)
                    OutlinedButton.icon(
                      onPressed: _reading ? null : () => _read(_pdf),
                      icon: const Icon(Icons.picture_as_pdf_outlined, size: 18),
                      label: Text(
                        _pdfFile == null
                            ? 'Read from a PDF'
                            : 'Read a different PDF',
                      ),
                    ),
                  // The rest of the document, offered explicitly and one batch
                  // at a time. Not automatic: every page is an image sent to
                  // the model, and a forty-page guide read whole without being
                  // asked is a bill nobody agreed to.
                  if (_pdfFile case final PickedPdf picked)
                    if (PdfBatches.next(
                          pageCount: picked.pageCount,
                          alreadyRead: _pagesRead,
                        )
                        case final List<int> next when next.isNotEmpty)
                      OutlinedButton.icon(
                        onPressed: _reading ? null : () => _read(_nextPdfBatch),
                        icon: const Icon(Icons.more_horiz, size: 18),
                        label: Text(
                          'Read ${PdfBatches.describe(next, pageCount: picked.pageCount).toLowerCase()}',
                        ),
                      ),
                ],
              ),
              const SizedBox(height: HearthSpacing.sm),
              // What was read, in the document's own terms. The whole reason
              // this is here: six pages of eighteen is a fine offer, and six
              // pages of eighteen described as "the menu" is a wrong answer
              // with no way to notice.
              if (_pdfFile case final PickedPdf picked) ...<Widget>[
                Text(
                  <String>[
                    picked.name,
                    if (_pagesReadSaid case final String said)
                      '$said read'
                    else
                      '${picked.pageCount} pages',
                    if (PdfBatches.remaining(
                          pageCount: picked.pageCount,
                          alreadyRead: _pagesRead,
                        )
                        case final int left
                        when left > 0 && _pagesRead.isNotEmpty)
                      '$left not read yet',
                  ].join(' · '),
                  style: context.text.metadata.copyWith(
                    color: colors.textMuted,
                  ),
                ),
                if (_pagesFailed.isNotEmpty) ...<Widget>[
                  const SizedBox(height: HearthSpacing.xs),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      // An icon as well as the colour, never colour alone
                      // (spec §6.3).
                      Icon(
                        Icons.report_problem_outlined,
                        size: 18,
                        color: colors.error,
                      ),
                      const SizedBox(width: HearthSpacing.xs),
                      Expanded(
                        child: Text(
                          '${PdfBatches.describe(_pagesFailed, pageCount: picked.pageCount)} '
                          'would not render, so nothing on it was read. It '
                          'will be offered again, or screenshot it instead.',
                          style: context.text.metadata.copyWith(
                            color: colors.error,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
                const SizedBox(height: HearthSpacing.sm),
              ],
              if (_readError case final String message) ...<Widget>[
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Icon(Icons.error_outline, size: 18, color: colors.error),
                    const SizedBox(width: HearthSpacing.xs),
                    Expanded(
                      child: Text(
                        message,
                        style: context.text.metadata.copyWith(
                          color: colors.error,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: HearthSpacing.sm),
              ],
            ],
            // Outside the block above, which only renders where there is an AI
            // backend. A save failure has nothing to do with whether one
            // exists — pasting a menu by hand and pressing Save is the
            // ordinary path — and putting it in there hid the message on
            // exactly the builds most likely to need it.
            //
            // Not a snackbar: one over a screen holding thirty unsaved rows
            // is gone before it has been read, and this says what to do next.
            if (_saveError case final String message) ...<Widget>[
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Icon(Icons.error_outline, size: 18, color: colors.error),
                  const SizedBox(width: HearthSpacing.xs),
                  Expanded(
                    child: Text(
                      message,
                      style: context.text.metadata.copyWith(
                        color: colors.error,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: HearthSpacing.sm),
            ],
            Text(
              'Or paste published nutrition',
              style: context.text.label.copyWith(color: colors.textSecondary),
            ),
            const SizedBox(height: HearthSpacing.xs),
            TextField(
              key: const Key('menu-paste'),
              controller: _pasted,
              maxLines: 8,
              minLines: 4,
              onChanged: (String _) =>
                  setState(() => _uncertain = const <AiUncertainty>[]),
              style: context.text.body,
              decoration: const InputDecoration(
                hintText: 'Chicken, 4 oz, 180, 32, 0, 7',
              ),
            ),
            const SizedBox(height: HearthSpacing.md),
            FormSection(
              title: 'Enter a published item manually',
              sectionKey: const Key('type-an-item'),
              expanded: _typingItem,
              onExpandedChanged: (bool open) =>
                  setState(() => _typingItem = open),
              children: <Widget>[
                const SizedBox(height: HearthSpacing.sm),
                Text(
                  'The restaurant\'s own published figures, copied. Hearth '
                  'does not estimate a menu item.',
                  style: context.text.metadata.copyWith(
                    color: colors.textMuted,
                  ),
                ),
                const SizedBox(height: HearthSpacing.md),
                TextField(
                  key: const Key('typed-item-name'),
                  controller: _itemName,
                  textCapitalization: TextCapitalization.words,
                  onChanged: (String _) => setState(() {}),
                  style: context.text.body,
                  decoration: const InputDecoration(
                    labelText: 'Item',
                    hintText: 'Nuggets (8 count)',
                  ),
                ),
                const SizedBox(height: HearthSpacing.sm),
                TextField(
                  key: const Key('typed-item-section'),
                  controller: _itemSection,
                  textCapitalization: TextCapitalization.words,
                  style: context.text.body,
                  decoration: const InputDecoration(
                    labelText: 'Menu section',
                    hintText: 'Entrées · optional',
                  ),
                ),
                const SizedBox(height: HearthSpacing.sm),
                TextField(
                  key: const Key('typed-item-portion'),
                  controller: _itemPortion,
                  style: context.text.body,
                  decoration: const InputDecoration(
                    labelText: 'Portion',
                    hintText: '8 pieces',
                  ),
                ),
                const SizedBox(height: HearthSpacing.sm),
                Wrap(
                  spacing: HearthSpacing.sm,
                  runSpacing: HearthSpacing.sm,
                  children: <Widget>[
                    for (final (String label, Key key, TextEditingController c)
                        in <(String, Key, TextEditingController)>[
                          ('Calories', const Key('typed-item-kcal'), _itemKcal),
                          (
                            'Protein (g)',
                            const Key('typed-item-protein'),
                            _itemProtein,
                          ),
                          (
                            'Carbs (g)',
                            const Key('typed-item-carb'),
                            _itemCarb,
                          ),
                          ('Fat (g)', const Key('typed-item-fat'), _itemFat),
                        ])
                      SizedBox(
                        width: 150,
                        child: TextField(
                          key: key,
                          controller: c,
                          keyboardType: TextInputType.number,
                          onChanged: (String _) => setState(() {}),
                          style: context.text.body,
                          decoration: InputDecoration(labelText: label),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: HearthSpacing.md),
                Align(
                  alignment: Alignment.centerLeft,
                  child: FilledButton(
                    key: const Key('add-typed-item'),
                    onPressed: _itemIsUsable ? _addTypedItem : null,
                    child: const Text('Add to the list'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: HearthSpacing.lg),
            // Under the paste box, not above it. These are facts *about* the
            // document, and asking for them before there is a document to
            // describe puts two optional fields between somebody and the one
            // thing this screen is for (review §6.2.4).
            Text(
              'Where these numbers came from',
              style: context.text.label.copyWith(color: colors.textSecondary),
            ),
            const SizedBox(height: HearthSpacing.xs),
            TextField(
              controller: _source,
              style: context.text.body,
              decoration: const InputDecoration(
                labelText: 'Source',
                hintText: 'chipotle.com/nutrition · optional',
              ),
            ),
            const SizedBox(height: HearthSpacing.sm),
            _DocumentDateRow(
              date: _documentDate,
              onPick: _pickDocumentDate,
              onClear: () => setState(() => _documentDate = null),
            ),
            const SizedBox(height: HearthSpacing.lg),
            if (lines.isEmpty)
              Text(
                'Nothing pasted yet.',
                style: context.text.body.copyWith(color: colors.textMuted),
              )
            else ...<Widget>[
              // What the model would not vouch for, above the rows it
              // produced. A value taken from the wrong column reads perfectly
              // and is wrong in every day it is later logged into, so a
              // flagged doubt is worth more than a clean-looking list.
              if (_uncertain.isNotEmpty) ...<Widget>[
                Container(
                  decoration: BoxDecoration(
                    color: colors.surface,
                    borderRadius: BorderRadius.circular(HearthRadius.md),
                    border: Border.all(color: colors.overAccent),
                  ),
                  padding: const EdgeInsets.all(HearthSpacing.md),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          Icon(
                            Icons.error_outline,
                            size: 18,
                            color: colors.overAccent,
                          ),
                          const SizedBox(width: HearthSpacing.xs),
                          Text(
                            'Check these before saving',
                            style: context.text.body,
                          ),
                        ],
                      ),
                      for (final AiUncertainty doubt in _uncertain) ...<Widget>[
                        const SizedBox(height: HearthSpacing.xs),
                        Text(
                          '${doubt.field}: ${doubt.note}',
                          style: context.text.metadata.copyWith(
                            color: colors.textSecondary,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: HearthSpacing.md),
              ],
              Text(
                unreadable == 0
                    ? '$usable to add'
                    : '$usable to add · $unreadable Hearth could not read',
                style: context.text.sectionHeader,
              ),
              const SizedBox(height: HearthSpacing.sm),
              for (final MenuImportLine line in lines) ...<Widget>[
                if (line.isHeading)
                  Padding(
                    padding: const EdgeInsets.only(top: HearthSpacing.sm),
                    child: Text(line.name, style: context.text.sectionHeader),
                  )
                else
                  _LineRow(line: line),
                const SizedBox(height: HearthSpacing.sm),
              ],
            ],
          ],
        ),
      ),
    );
  }
}

/// One read line, and what became of it.
class _LineRow extends StatelessWidget {
  const _LineRow({required this.line});

  final MenuImportLine line;

  @override
  Widget build(BuildContext context) {
    final HearthColors colors = context.colors;
    final bool ok = line.isUsable;

    return Semantics(
      label: ok
          ? '${line.name}, ${_summary()}'
          : '${line.raw}. Not read: ${line.problem}',
      excludeSemantics: true,
      child: Container(
        decoration: BoxDecoration(
          color: colors.surface,
          borderRadius: BorderRadius.circular(HearthRadius.md),
          border: Border.all(color: ok ? colors.outline : colors.error),
        ),
        padding: const EdgeInsets.all(HearthSpacing.md),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            // Icon and words, never colour alone (§6.3).
            Icon(
              ok ? Icons.check_circle_outline : Icons.error_outline,
              size: 18,
              color: ok ? colors.goodAccent : colors.error,
            ),
            const SizedBox(width: HearthSpacing.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    ok ? line.name : line.raw.trim(),
                    style: context.text.ingredient,
                  ),
                  const SizedBox(height: HearthSpacing.xxs),
                  Text(
                    ok ? _summary() : line.problem!,
                    style: context.text.metadata.copyWith(
                      color: ok ? colors.textMuted : colors.error,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// What this line will be saved as, in the words the food will wear.
  /// A real minus sign rather than a hyphen, and the word as well as the
  /// sign: a deduction has to read as one to a screen reader too (§6.3).
  static String _signed(double value, String suffix) =>
      value < 0 ? '−${value.abs().round()}$suffix' : '${value.round()}$suffix';

  String _summary() {
    final String portion = QuantityFormat.format(line.portion!);
    final List<String> parts = <String>[
      _signed(line.macros.kcal, ' kcal'),
      _signed(line.macros.proteinG, 'g protein'),
      _signed(line.macros.carbG, 'g carbs'),
      _signed(line.macros.fatG, 'g fat'),
    ];
    final String head = line.isModifier ? 'Takes away · ' : '';
    return '$head$portion · ${parts.join(' · ')}';
  }
}

/// The date printed on the document, asked for once and shown as a word.
class _DocumentDateRow extends StatelessWidget {
  const _DocumentDateRow({
    required this.date,
    required this.onPick,
    required this.onClear,
  });

  final DateTime? date;
  final VoidCallback onPick;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final HearthColors colors = context.colors;
    // A wrap, not a row: a label, a date and two buttons are wider than a
    // small phone at large text, and the layout is what gives way (§6.3).
    return Wrap(
      spacing: HearthSpacing.sm,
      runSpacing: HearthSpacing.xs,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: <Widget>[
        Text(
          date == null
              ? 'No date on the document'
              : 'Dated ${date!.day} ${monthName(date!)} ${date!.year}',
          style: context.text.body.copyWith(color: colors.textSecondary),
        ),
        TextButton(
          onPressed: onPick,
          child: Text(date == null ? 'Add the date' : 'Change'),
        ),
        if (date != null)
          TextButton(onPressed: onClear, child: const Text('Clear')),
      ],
    );
  }
}
