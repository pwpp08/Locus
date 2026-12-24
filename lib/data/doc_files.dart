// The app's own files that live beside the database: coach chats, meal
// photos and the profile picture.

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

String? _docs;

/// Learn where the documents folder is now. Call once before the first screen.
Future<void> initDocFiles() async {
  try {
    _docs = (await getApplicationDocumentsDirectory()).path;
  } catch (_) {
    // No plugin in this isolate: stored paths are used as they are.
  }
}

/// [stored], or the same file where the documents folder is today. iOS moves
/// an app's container when it is updated or re-signed, so an absolute path
/// saved earlier can go stale while the file itself is still there.
String resolveDocFile(String stored, {String folder = ''}) {
  final docs = _docs;
  if (docs == null || stored.isEmpty || File(stored).existsSync()) {
    return stored;
  }
  final moved = p.join(docs, folder, p.basename(stored));
  return File(moved).existsSync() ? moved : stored;
}

/// "Delete everything": the files no database wipe reaches.
Future<void> deleteDocFiles() async {
  final docs = await getApplicationDocumentsDirectory();
  final own = RegExp(r'^(coach_s_|coach_idx_|profile_photo_)');
  await for (final e in docs.list()) {
    final name = p.basename(e.path);
    if (e is File && own.hasMatch(name)) {
      await e.delete();
    } else if (e is Directory && name == 'food_photos') {
      await e.delete(recursive: true);
    }
  }
}
