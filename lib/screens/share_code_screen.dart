import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:qr_flutter/qr_flutter.dart';
import 'package:share_plus/share_plus.dart';

import '../config.dart';
import 'scan_screen.dart';

class ShareCodeScreen extends StatefulWidget {
  final File file;
  const ShareCodeScreen({super.key, required this.file});

  @override
  State<ShareCodeScreen> createState() => _ShareCodeScreenState();
}

class _ShareCodeScreenState extends State<ShareCodeScreen> {
  bool _loading = true;
  String? _code;
  String? _error;

  @override
  void initState() {
    super.initState();
    _upload();
  }

  Future<void> _upload() async {
    try {
      final req = http.MultipartRequest('POST', Uri.parse(AppConfig.uploadUrl))
        ..files.add(
            await http.MultipartFile.fromPath('photo', widget.file.path));
      final res = await http.Response.fromStream(await req.send());
      if (res.statusCode != 200) throw 'Server error ${res.statusCode}';
      final code = jsonDecode(res.body)['code'] as String;
      if (mounted) {
        setState(() {
          _code = code;
          _loading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = '$e';
          _loading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Bagikan via Kode'),
        backgroundColor: Colors.black,
      ),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: _loading
              ? const CircularProgressIndicator()
              : _error != null
                  ? Text('Gagal upload:\n$_error',
                      textAlign: TextAlign.center)
                  : Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          padding: const EdgeInsets.all(12),
                          color: Colors.white,
                          child: QrImageView(data: _code!, size: 220),
                        ),
                        const SizedBox(height: 20),
                        SelectableText(
                          _code!,
                          style: const TextStyle(
                            fontSize: 28,
                            fontWeight: FontWeight.bold,
                            letterSpacing: 4,
                          ),
                        ),
                        const SizedBox(height: 24),
                        FilledButton.icon(
                          icon: const Icon(Icons.share),
                          label: const Text('Bagikan kode'),
                          onPressed: () => Share.share(
                            'Lihat foto saya di VexCam: kode ${_code!}\n'
                            '${AppConfig.downloadBase}${_code!}',
                          ),
                        ),
                        const SizedBox(height: 12),
                        OutlinedButton.icon(
                          icon: const Icon(Icons.qr_code_scanner),
                          label: const Text('Scan kode orang lain'),
                          onPressed: () => Navigator.push(
                            context,
                            MaterialPageRoute(
                                builder: (_) => const ScanScreen()),
                          ),
                        ),
                      ],
                    ),
        ),
      ),
    );
  }
}
