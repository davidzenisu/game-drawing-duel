import 'package:flutter/widgets.dart';
import 'package:path_provider/path_provider.dart';

import 'device_files.dart';
import 'soloud_engine.dart';
import 'sound_device.dart';

/// Opens the app's storage and picks its sound engine. Before anything reads
/// the settings, which it does synchronously. Tests don't call it: there,
/// nothing is kept or heard.
Future<void> prepareDevice() async {
  WidgetsFlutterBinding.ensureInitialized();
  SoundOutput.engine = SoLoudEngine();
  try {
    DeviceFiles.root = await getApplicationSupportDirectory();
  } catch (_) {
    // Nothing is kept: the game runs all the same.
  }
}
