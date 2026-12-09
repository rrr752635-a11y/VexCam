import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import 'received_photo_screen.dart';

class ScanScreen extends StatefulWidget {
  const ScanScreen({super.key});

  @override
  State<ScanScreen> createState() => _ScanScreenState();
}

class _ScanScreenState extends State<ScanScreen> {
  bool _handled = false;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Scan Kode VexCam'),
        backgroundColor: Colors.black,
      ),
      body: MobileScanner(
        onDetect: (capture) {
          if (_handled || capture.barcodes.isEmpty) return;
          final raw = capture.barcodes.first.rawValue;
          if (raw == null || raw.isEmpty) return;
          _handled = true;
          // Terima kode saja, atau link lengkap (ambil bagian terakhir)
          final code = raw.split('/').last.trim();
          Navigator.pushReplacement(
            context,
            MaterialPageRoute(
                builder: (_) => ReceivedPhotoScreen(code: code)),
          );
        },
      ),
    );
  }
}
