// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:path/path.dart' as p;

// Project imports:
import '../../../foundation/filesystem.dart';
import '../../backups/utils/backup_utils.dart';
import 'my_lists.dart';

final _notInFileName = RegExp(r'[^\p{L}\p{N}_-]+', unicode: true);

/// The tags of the titles that are on, as a search that leaves them out, such
/// as `-elden_ring -naruto`.
String excludedTagsOf(MyList list) => {
  for (final title in list.counted)
    if (title.enabled)
      for (final tag in title.tags ?? const <String>[]) '-$tag',
}.join(' ');

final listExporterProvider = Provider(ListExporter.new);

class ListExporter {
  const ListExporter(this._ref);

  final Ref _ref;

  /// Writes [excludedTagsOf] to a new text file, and returns its name.
  Future<String> export(MyList list, String directory) async {
    await BackupUtils.ensureStoragePermissions(_ref);

    final name = list.name
        .replaceAll(_notInFileName, '_')
        .replaceAll(RegExp(r'^_+|_+$'), '');
    final time = DateFormat('yyyy.MM.dd.HH.mm.ss').format(DateTime.now());
    final file = '${name.isEmpty ? 'list' : name}_tags_$time.txt';
    await _ref
        .read(appFileSystemProvider)
        .writeString(p.join(directory, file), excludedTagsOf(list));
    return file;
  }
}
