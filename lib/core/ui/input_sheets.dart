import 'package:aptechka/core/ui/app_button.dart';
import 'package:aptechka/core/ui/app_field.dart';
import 'package:aptechka/core/ui/app_sheet.dart';
import 'package:aptechka/core/ui/form_section.dart';
import 'package:aptechka/core/ui/radio_row.dart';
import 'package:flutter/material.dart';

/// One value of a short list, like «Форма выпуска» (894:17472): a «radio
/// row» group, a tap chooses.
Future<T?> showChoiceSheet<T extends Object>(
  BuildContext context, {
  required String title,
  required List<T> values,
  required T? selected,
  required String Function(T) label,
}) => showAppSheet<T>(
  context: context,
  title: title,
  builder: (sheetContext) => RadioRowGroup(
    children: [
      for (final value in values)
        RadioRow(
          label: label(value),
          selected: value == selected,
          onTap: () => Navigator.pop(sheetContext, value),
        ),
    ],
  ),
);

/// A one-field sheet, like «Новое место» (827:5848). [validate] returns the
/// error under the field, or `null` when the text can be saved.
Future<String?> showTextSheet(
  BuildContext context, {
  required String title,
  required String label,
  required String actionLabel,
  String initial = '',
  String caption = '',
  int maxLength = 40,
  TextInputType? keyboardType,
  String? Function(String)? validate,
}) => showAppSheet<String>(
  context: context,
  title: title,
  builder: (_) => _TextEditor(
    label: label,
    actionLabel: actionLabel,
    initial: initial,
    caption: caption,
    maxLength: maxLength,
    keyboardType: keyboardType,
    validate: validate,
  ),
);

/// A whole number from [min] to [max], e.g. «Свой срок».
Future<int?> showNumberSheet(
  BuildContext context, {
  required String title,
  required String label,
  required int initial,
  required int min,
  required int max,
}) async {
  final range = 'Число от $min до $max';
  final text = await showTextSheet(
    context,
    title: title,
    label: label,
    actionLabel: 'Готово',
    initial: '$initial',
    caption: range,
    maxLength: '$max'.length,
    keyboardType: TextInputType.number,
    validate: (value) {
      final number = int.tryParse(value);
      return number == null || number < min || number > max ? range : null;
    },
  );
  return text == null ? null : int.parse(text);
}

class _TextEditor extends StatefulWidget {
  const _TextEditor({
    required this.label,
    required this.actionLabel,
    required this.initial,
    required this.caption,
    required this.maxLength,
    required this.keyboardType,
    required this.validate,
  });
  final String label;
  final String actionLabel;
  final String initial;
  final String caption;
  final int maxLength;
  final TextInputType? keyboardType;
  final String? Function(String)? validate;

  @override
  State<_TextEditor> createState() => _TextEditorState();
}

class _TextEditorState extends State<_TextEditor> {
  // The old value is selected, so typing replaces it.
  late final _text = TextEditingController.fromValue(
    TextEditingValue(
      text: widget.initial,
      selection: TextSelection(
        baseOffset: 0,
        extentOffset: widget.initial.length,
      ),
    ),
  );

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  String get _value => _text.text.trim();
  String? get _error => _value.isEmpty ? null : widget.validate?.call(_value);
  bool get _valid => _value.isNotEmpty && _error == null;

  void _submit() {
    if (_valid) Navigator.pop(context, _value);
  }

  @override
  Widget build(BuildContext context) {
    final error = _error;
    final caption = error ?? widget.caption;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppField(
          label: widget.label,
          controller: _text,
          autofocus: true,
          error: error != null,
          maxLength: widget.maxLength,
          keyboardType: widget.keyboardType,
          onChanged: (_) => setState(() {}),
          onSubmitted: (_) => _submit(),
        ),
        if (caption.isNotEmpty) ...[
          const SizedBox(height: 8),
          FieldCaption(caption, error: error != null),
        ],
        const SizedBox(height: 16),
        AppButton(
          label: widget.actionLabel,
          onPressed: _valid ? _submit : null,
        ),
      ],
    );
  }
}
