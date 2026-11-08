import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import 'app.dart';
import 'data/session.dart';

/// Presentia Demo: aplikasi terpisah untuk demonstrasi. Tidak terhubung ke database;
/// satu-satunya akses jaringan adalah ubin peta CARTO.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: Brightness.dark,
    statusBarBrightness: Brightness.light,
  ));

  final session = Session();
  runApp(ChangeNotifierProvider.value(value: session, child: const PresentiaApp()));
  session.start();
}
