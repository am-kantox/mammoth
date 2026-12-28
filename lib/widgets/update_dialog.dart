import 'package:material_ui/material_ui.dart';

import '../services/update_service.dart';
import '../theme/mammoth_theme.dart';

/// Displays an update prompt dialog with release notes, download progress
/// (for in-app Android APK self-update), and Skip / Later / Update actions.
Future<void> showUpdateAvailableDialog(
  BuildContext context, {
  required UpdateService updateService,
  required ReleaseUpdateInfo update,
}) {
  return showDialog<void>(
    context: context,
    barrierDismissible: true,
    builder: (context) =>
        _UpdateDialog(updateService: updateService, update: update),
  );
}

class _UpdateDialog extends StatefulWidget {
  const _UpdateDialog({required this.updateService, required this.update});

  final UpdateService updateService;
  final ReleaseUpdateInfo update;

  @override
  State<_UpdateDialog> createState() => _UpdateDialogState();
}

class _UpdateDialogState extends State<_UpdateDialog> {
  bool _downloading = false;
  double? _progress;
  String? _error;

  Future<void> _startUpdate() async {
    setState(() {
      _downloading = true;
      _progress = null;
      _error = null;
    });
    try {
      await widget.updateService.downloadAndInstall(
        widget.update,
        onProgress: (p) {
          if (mounted) setState(() => _progress = p);
        },
      );
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      if (mounted) {
        setState(() {
          _downloading = false;
          _error = e.toString();
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = MammothPalette.of(context);
    final update = widget.update;
    final directInstall =
        widget.updateService.supportsDirectInAppInstall &&
        update.bestAsset != null &&
        update.bestAsset!.name.toLowerCase().endsWith('.apk');

    return AlertDialog(
      title: Text('Update available: ${update.tagName}'),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 320, maxWidth: 420),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Current version: v${widget.updateService.currentVersion} → ${update.tagName}',
                style: TextStyle(fontSize: 12.5, color: palette.textSecondary),
              ),
              if (update.bestAsset != null) ...[
                const SizedBox(height: 4),
                Text(
                  update.bestAsset!.name,
                  style: TextStyle(fontSize: 12, color: palette.textSecondary),
                ),
              ],
              if (update.notes.isNotEmpty) ...[
                const SizedBox(height: 12),
                Text(update.notes, style: const TextStyle(fontSize: 13.5)),
              ],
              if (_downloading) ...[
                const SizedBox(height: 16),
                LinearProgressIndicator(value: _progress),
                const SizedBox(height: 6),
                Text(
                  _progress != null
                      ? 'Downloading… ${(_progress! * 100).round()}%'
                      : 'Downloading update…',
                  style: TextStyle(fontSize: 12, color: palette.textSecondary),
                ),
              ],
              if (_error != null) ...[
                const SizedBox(height: 12),
                Text(
                  _error!,
                  style: const TextStyle(
                    fontSize: 12.5,
                    color: Colors.redAccent,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _downloading
              ? null
              : () async {
                  await widget.updateService.skipVersion(update.version);
                  if (context.mounted) Navigator.of(context).pop();
                },
          child: const Text('Skip'),
        ),
        TextButton(
          onPressed: _downloading ? null : () => Navigator.of(context).pop(),
          child: const Text('Later'),
        ),
        FilledButton(
          onPressed: _downloading ? null : _startUpdate,
          child: Text(directInstall ? 'Update now' : 'Download'),
        ),
      ],
    );
  }
}
