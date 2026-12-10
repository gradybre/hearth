import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/hearth_colors.dart';
import '../theme/hearth_spacing.dart';
import '../theme/hearth_theme.dart';

/// A number pad that carries a decimal point.
///
/// `TextInputType.number` gives digits alone on iOS, which is why every macro
/// on the food editor had to be a whole number — 3.6 g of fat could not be
/// typed. Lives here rather than in one screen because every form that takes
/// an amount wants it.
const TextInputType decimalKeyboard = TextInputType.numberWithOptions(
  decimal: true,
);

/// A labelled field driven by a value rather than a controller, so the parent
/// can hold its draft as immutable state.
///
/// Lifted out of `food_editor_screen.dart`, which had it private, while
/// `recipe_editor_screen.dart` carried a second copy under another name. Two
/// private copies of one widget is how two forms drift apart: the food
/// editor's grew `errorText` and the recipe editor's did not, so a recipe
/// field could not say what was wrong with it.
///
/// **[focusNode] and [fieldKey] are why this is public.** An error the person
/// cannot see is not an error message (F01, W3C error identification). Saving
/// has to be able to scroll to the first blocking field and put the cursor in
/// it, and it can only do that if something outside the field holds a handle
/// on it. The field itself stays ignorant of validation; it is given a
/// message, a node and a key, and the form decides.
class LabelledField extends StatefulWidget {
  const LabelledField({
    required this.label,
    required this.value,
    required this.onChanged,
    this.hint,
    this.errorText,
    this.helperText,
    this.keyboardType,
    this.inputFormatters,
    this.textCapitalization = TextCapitalization.none,
    this.textInputAction,
    this.maxLines = 1,
    this.enabled = true,
    this.focusNode,
    this.fieldKey,
    super.key,
  });

  final String label;
  final String value;
  final String? hint;

  /// The correction to make, in words. "Enter a serving amount greater than
  /// zero", never "Invalid input" — a message that does not say what to do
  /// leaves the person exactly where the silent failure did.
  final String? errorText;

  /// Standing guidance, shown when there is no error to show instead.
  final String? helperText;

  final TextInputType? keyboardType;
  final List<TextInputFormatter>? inputFormatters;
  final TextCapitalization textCapitalization;
  final TextInputAction? textInputAction;
  final int maxLines;
  final bool enabled;

  /// Held by the form so it can focus this field when saving stops here.
  final FocusNode? focusNode;

  /// Attached to the outermost box so `Scrollable.ensureVisible` can bring
  /// the label into view, not just the input under it. Scrolling to the
  /// `TextField` alone puts the thing that names it off the top of the screen.
  final Key? fieldKey;

  final ValueChanged<String> onChanged;

  @override
  State<LabelledField> createState() => _LabelledFieldState();
}

class _LabelledFieldState extends State<LabelledField> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.value,
  );

  @override
  void didUpdateWidget(LabelledField oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Only adopt an external change; never fight the user's cursor.
    if (widget.value != _controller.text) {
      _controller.text = widget.value;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final HearthColors colors = context.colors;
    return Column(
      key: widget.fieldKey,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          widget.label,
          style: context.text.metadata.copyWith(color: colors.textSecondary),
        ),
        const SizedBox(height: HearthSpacing.xs),
        TextField(
          controller: _controller,
          focusNode: widget.focusNode,
          onChanged: widget.onChanged,
          keyboardType: widget.keyboardType,
          inputFormatters: widget.inputFormatters,
          textCapitalization: widget.textCapitalization,
          textInputAction: widget.textInputAction,
          maxLines: widget.maxLines,
          enabled: widget.enabled,
          style: context.text.body,
          decoration: InputDecoration(
            hintText: widget.hint,
            errorText: widget.errorText,
            // Only when there is no error: two lines of guidance under one
            // field is how a form stops being read at all.
            helperText: widget.errorText == null ? widget.helperText : null,
          ),
        ),
      ],
    );
  }
}
