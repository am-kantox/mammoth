import 'package:url_launcher/url_launcher.dart';

import 'update_service.dart';

bool get supportsDirectInAppInstall => false;

String currentUpdatePlatform() => 'web';

Future<void> downloadAndInstallUpdate({
  required ReleaseUpdateInfo update,
  void Function(double? progress)? onProgress,
}) async {
  final target = update.downloadUrl;
  final uri = Uri.tryParse(target);
  if (uri != null) {
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }
}
