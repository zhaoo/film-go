import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'viewfinder.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  runApp(const FilmGo());
}

class FilmGo extends StatelessWidget {
  const FilmGo({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'FilmGo',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.dark,
        scaffoldBackgroundColor: Colors.black,
        colorSchemeSeed: const Color(0xffed3028),
        useMaterial3: true,
      ),
      home: const Viewfinder(),
    );
  }
}
