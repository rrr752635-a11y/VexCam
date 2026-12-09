import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import '../config.dart';
import '../services/photo_store.dart';

class ReceivedPhotoScreen extends StatefulWidget {
  final String code;
  const ReceivedPhotoScreen({super.key, required this.code});

  @override
  State<ReceivedPhotoScreen> createState() => _ReceivedPhotoScreenState();
}

class _ReceivedPhotoScreenState extends State<ReceivedPhotoScreen> {
  Uint8List? _bytes;
  String? _error;

  @override
  void initState() {
    super.initState();
    _download();
  }

  Future<void> _download() async {
    try {
      final res =
          await http.get(Uri.parse('${AppConfig.downloadBase}${widget.code}'));
      if (res.statusCode != 200) {
        throw 'Foto tidak ditemukan (${res.statusCode})';
      }
      if (mounted) setState(() => _bytes = res.bodyBytes);
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  Future<void> _save() async {
    await PhotoStore.saveBytes(_bytes!);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Tersimpan di galeri VexCam')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text('Foto ${widget.code}'),
        backgroundColor: Colors.black,
      ),
      body: _error != null
          ? Center(child: Text(_error!, textAlign: TextAlign.center))
          : _bytes == null
              ? const Center(child: CircularProgressIndicator())
              : Column(
                  children: [
                    Expanded(
                      child: InteractiveViewer(
                        child: Image.memory(_bytes!),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.all(16),
                      child: FilledButton.icon(
                        icon: const Icon(Icons.download),
                        label: const Text('Simpan ke galeri'),
                        onPressed: _save,
                      ),
                    ),
                  ],
                ),
    );
  }
}
