import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

/// Whether [handOverFile] shares the file rather than downloading it.
const sharesFiles = true;

/// Opens the share sheet for [bytes] as a file named [name]. Done once it's
/// closed, also without having shared anything.
Future<void> handOverFile(Uint8List bytes, {required String name, required String mimeType}) async {
  final folder = Directory('${(await getTemporaryDirectory()).path}/handed_over');
  // The one before: `share_plus` shares a copy of its own.
  if (await folder.exists()) await folder.delete(recursive: true);
  await folder.create(recursive: true);
  final file = await File('${folder.path}/$name').writeAsBytes(bytes);
  await SharePlus.instance.share(ShareParams(files: [XFile(file.path, mimeType: mimeType)]));
}
