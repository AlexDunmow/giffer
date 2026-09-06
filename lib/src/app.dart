import 'package:flutter/material.dart';

import 'controller/giffer_controller.dart';
import 'screens/home_screen.dart';
import 'theme.dart';

class GifferApp extends StatelessWidget {
  const GifferApp({required this.controller, super.key});

  final GifferController controller;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Giffer',
      debugShowCheckedModeBanner: false,
      theme: buildGifferTheme(),
      home: GifferHomeScreen(controller: controller),
    );
  }
}
