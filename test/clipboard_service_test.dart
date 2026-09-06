import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:giffer/src/services/clipboard_service.dart';
import 'package:super_clipboard/super_clipboard.dart';

void main() {
  test('copying registers GIF data without reading the file eagerly', () async {
    final root = await Directory.systemTemp.createTemp('giffer-clipboard-');
    addTearDown(() => root.delete(recursive: true));
    final file = File('${root.path}/reaction.gif');
    await file.writeAsBytes('GIF89a-test'.codeUnits);
    final writer = _RecordingWriter();
    var loaded = false;
    final service = SuperClipboardService(
      clipboard: writer,
      loadFile: (file) async {
        loaded = true;
        return Uint8List.fromList(await file.readAsBytes());
      },
    );

    await service.copyGif(file);

    expect(loaded, isFalse);
    expect(writer.items, hasLength(1));
    expect(writer.items.single.suggestedName, 'reaction.gif');
    expect(writer.items.single.data, hasLength(3));
  });
}

class _RecordingWriter implements ClipboardWriter {
  List<DataWriterItem> items = const [];

  @override
  Future<void> write(Iterable<DataWriterItem> items) async {
    this.items = items.toList();
  }
}
