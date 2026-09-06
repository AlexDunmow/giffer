import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:super_clipboard/super_clipboard.dart';

abstract interface class GifClipboardService {
  Future<void> copyGif(File file);
  Future<ClipboardGifContent?> readGif();
}

class ClipboardGifContent {
  const ClipboardGifContent({this.bytes, this.uri, this.suggestedName});

  final Uint8List? bytes;
  final Uri? uri;
  final String? suggestedName;
}

class SuperClipboardService implements GifClipboardService {
  SuperClipboardService({
    ClipboardWriter? clipboard,
    Future<Uint8List> Function(File file)? loadFile,
  }) : _clipboard = clipboard,
       _loadFile = loadFile ?? _readFile;

  final ClipboardWriter? _clipboard;
  final Future<Uint8List> Function(File file) _loadFile;

  @override
  Future<void> copyGif(File file) async {
    final clipboard = _clipboard ?? SystemClipboard.instance;
    if (clipboard == null) {
      throw UnsupportedError('The system clipboard is unavailable.');
    }

    final fileUri = file.absolute.uri;
    final item = DataWriterItem(suggestedName: _fileName(file.path));
    item.add(Formats.gif.lazy(() => _loadFile(file)));
    item.add(Formats.fileUri(fileUri));
    item.add(Formats.plainText(fileUri.toString()));
    await clipboard.write([item]);
  }

  @override
  Future<ClipboardGifContent?> readGif() async {
    final clipboard = SystemClipboard.instance;
    if (clipboard == null) {
      throw UnsupportedError('The system clipboard is unavailable.');
    }

    final reader = await clipboard.read();
    if (reader.canProvide(Formats.gif)) {
      final result = Completer<ClipboardGifContent?>();
      final progress = reader.getFile(
        Formats.gif,
        (file) async {
          try {
            final content = ClipboardGifContent(
              bytes: await file.readAll(),
              suggestedName: file.fileName,
            );
            if (!result.isCompleted) result.complete(content);
          } on Object catch (error, stackTrace) {
            if (!result.isCompleted) {
              result.completeError(error, stackTrace);
            }
          }
        },
        onError: (error) {
          if (!result.isCompleted) result.completeError(error);
        },
      );
      if (progress != null) return result.future;
    }

    final fileUri = await reader.readValue(Formats.fileUri);
    if (fileUri != null) {
      return ClipboardGifContent(uri: fileUri);
    }

    final text = (await reader.readValue(Formats.plainText))?.trim();
    final uri = text == null ? null : Uri.tryParse(text);
    if (uri != null && (uri.isScheme('http') || uri.isScheme('https'))) {
      return ClipboardGifContent(uri: uri);
    }
    return null;
  }

  String _fileName(String path) => path.split(Platform.pathSeparator).last;

  static Future<Uint8List> _readFile(File file) => file.readAsBytes();
}
