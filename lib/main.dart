import 'package:flutter/material.dart';

import 'app/app.dart' if (dart.library.html) 'app/app_web.dart';
import 'app/windows_storage_startup.dart'
    if (dart.library.html) 'app/windows_storage_startup_web.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(await prepareWindowsStorage(const App()));
}
