import 'dart:io';
import 'package:share_plus/share_plus.dart';

class FileUtils {
  /// Opens the directory containing the file on desktop, or triggers the share sheet on mobile.
  static Future<void> openOrShareFile(String path, {String? shareSubject}) async {
    try {
      if (Platform.isWindows) {
        await Process.run('explorer.exe', ['/select,', path]);
      } else if (Platform.isMacOS) {
        await Process.run('open', ['-R', path]);
      } else if (Platform.isLinux) {
        await Process.run('xdg-open', [File(path).parent.path]);
      } else {
        await SharePlus.instance.share(
          ShareParams(
            files: [XFile(path)],
            subject: shareSubject ?? 'Exported File',
          ),
        );
      }
    } catch (e) {
      // Fail-safe fallback if process run fails or share fails
      try {
        await SharePlus.instance.share(
          ShareParams(
            files: [XFile(path)],
            subject: shareSubject ?? 'Exported File',
          ),
        );
      } catch (shareError) {
        rethrow;
      }
    }
  }
}
