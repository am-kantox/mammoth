import 'package:material_ui/material_ui.dart';

import '../l10n/app_localizations.dart';

/// A single-field prompt dialog that owns its [TextEditingController].
///
/// The controller must outlive the route's exit transition, so it is created
/// and disposed by this widget's [State] rather than by the caller. Disposing
/// it right after `showDialog` resolves throws "A TextEditingController was
/// used after being disposed" while the dialog is still animating out.
Future<String?> showTextPromptDialog(
  BuildContext context, {
  required String title,
  String? hintText,
  String? initialValue,
  TextInputType? keyboardType,
  String? confirmLabel,
}) {
  return showDialog<String>(
    context: context,
    builder: (_) => _TextPromptDialog(
      title: title,
      hintText: hintText,
      initialValue: initialValue,
      keyboardType: keyboardType,
      confirmLabel: confirmLabel,
    ),
  );
}

class _TextPromptDialog extends StatefulWidget {
  const _TextPromptDialog({
    required this.title,
    this.hintText,
    this.initialValue,
    this.keyboardType,
    this.confirmLabel,
  });

  final String title;
  final String? hintText;
  final String? initialValue;
  final TextInputType? keyboardType;
  final String? confirmLabel;

  @override
  State<_TextPromptDialog> createState() => _TextPromptDialogState();
}

class _TextPromptDialogState extends State<_TextPromptDialog> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.initialValue ?? '',
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return AlertDialog(
      title: Text(widget.title),
      content: TextField(
        controller: _controller,
        autofocus: true,
        keyboardType: widget.keyboardType,
        decoration: InputDecoration(hintText: widget.hintText),
        onSubmitted: (value) => Navigator.of(context).pop(value.trim()),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(_controller.text.trim()),
          child: Text(widget.confirmLabel ?? l10n.open),
        ),
      ],
    );
  }
}
