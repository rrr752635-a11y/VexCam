import 'dart:io';

import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';

import '../services/photo_store.dart';
import 'share_code_screen.dart';

class GalleryScreen extends StatefulWidget {
  const GalleryScreen({super.key});

  @override
  State<GalleryScreen> createState() => _GalleryScreenState();
}

class _GalleryScreenState extends State<GalleryScreen> {
  List<File> _files = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final f = await PhotoStore.list();
    if (mounted) setState(() => _files = f);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Galeri VexCam'),
        backgroundColor: Colors.black,
      ),
      body: _files.isEmpty
          ? const Center(child: Text('Belum ada foto'))
          : GridView.builder(
              padding: const EdgeInsets.all(4),
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 3,
                crossAxisSpacing: 4,
                mainAxisSpacing: 4,
              ),
              itemCount: _files.length,
              itemBuilder: (_, i) {
                final f = _files[i];
                final isVid = f.path.endsWith('.mp4');
                return GestureDetector(
                  onTap: () async {
                    await Navigator.push(context,
                        MaterialPageRoute(builder: (_) => ViewerScreen(file: f)));
                    _load();
                  },
                  child: isVid
                      ? Container(
                          color: Colors.grey[900],
                          child: const Icon(Icons.videocam, size: 32),
                        )
                      : Hero(
                          tag: f.path,
                          child: Image.file(f, fit: BoxFit.cover, cacheWidth: 300),
                        ),
                );
              },
            ),
    );
  }
}

class ViewerScreen extends StatelessWidget {
  final File file;
  const ViewerScreen({super.key, required this.file});

  @override
  Widget build(BuildContext context) {
    final isVid = file.path.endsWith('.mp4');
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        actions: [
          IconButton(
            tooltip: 'Bagikan file',
            icon: const Icon(Icons.share),
            onPressed: () => Share.shareXFiles([XFile(file.path)]),
          ),
          if (!isVid)
            IconButton(
              tooltip: 'Bagikan via kode',
              icon: const Icon(Icons.qr_code_2),
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => ShareCodeScreen(file: file)),
              ),
            ),
          IconButton(
            tooltip: 'Hapus',
            icon: const Icon(Icons.delete_outline),
            onPressed: () async {
              await PhotoStore.delete(file);
              if (context.mounted) Navigator.pop(context);
            },
          ),
        ],
      ),
      body: Center(
        child: isVid
            ? const Text('Video tersimpan. Gunakan tombol Bagikan untuk membuka.',
                textAlign: TextAlign.center)
            : Hero(
                tag: file.path,
                child: InteractiveViewer(child: Image.file(file)),
              ),
      ),
    );
  }
}
