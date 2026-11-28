import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';

import 'app.dart';
import 'core/health.dart';
import 'core/sources.dart';
import 'core/store.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();

  await SourceRepo.I.load();
  await Store.I.init();
  await HealthStore.I.init();

  runApp(const AntushengApp());
}
