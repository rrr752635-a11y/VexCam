import 'package:flutter/material.dart';
import 'screens/splash_screen.dart';

void main() => runApp(const VexCamApp());

class VexCamApp extends StatelessWidget {
  const VexCamApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'VexCam',
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark(useMaterial3: true).copyWith(
        scaffoldBackgroundColor: Colors.black,
        colorScheme: const ColorScheme.dark(primary: Color(0xFF00E5FF)),
      ),
      home: const SplashScreen(),
    );
  }
}
