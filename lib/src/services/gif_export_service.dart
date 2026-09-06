import 'dart:io';

import 'package:file_selector/file_selector.dart';

import '../models/gif_item.dart';

class GifExportService {
  bool get isSupported =>
      Platform.isLinux || Platform.isMacOS || Platform.isWindows;

  Future<String?> choosePath(GifItem item) async {
    final location = await getSaveLocation(
      suggestedName: suggestedFileName(item.title),
      acceptedTypeGroups: const [
        XTypeGroup(
          label: 'GIF image',
          extensions: ['gif'],
          mimeTypes: ['image/gif'],
          uniformTypeIdentifiers: ['com.compuserve.gif'],
        ),
      ],
      confirmButtonText: 'Save',
    );
    return location?.path;
  }

  Future<void> saveFile(File source, String destination) async {
    // Copying onto the same file (including through a link) can destroy it.
    final target = File(destination);
    if (await target.exists() &&
        await FileSystemEntity.identical(
          await source.resolveSymbolicLinks(),
          await target.resolveSymbolicLinks(),
        )) {
      return;
    }
    await source.copy(destination);
  }

  static String suggestedFileName(String title) {
    final stem = title
        .trim()
        .replaceFirst(RegExp(r'\.gif$', caseSensitive: false), '')
        .replaceAll(RegExp(r'[<>:"/\\|?*\x00-\x1f]'), '_')
        .replaceAll(RegExp(r'^[.\s]+|[.\s]+$'), '');
    return '${stem.isEmpty ? 'gif' : stem}.gif';
  }
}
