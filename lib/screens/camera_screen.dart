import 'dart:async';
import 'dart:io';

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';

import '../services/photo_store.dart';
import 'gallery_screen.dart';

class CameraScreen extends StatefulWidget {
  const CameraScreen({super.key});

  @override
  State<CameraScreen> createState() => _CameraScreenState();
}

class _CameraScreenState extends State<CameraScreen>
    with WidgetsBindingObserver, TickerProviderStateMixin {
  CameraController? _controller;
  List<CameraDescription> _cameras = [];
  int _camIndex = 0;
  FlashMode _flash = FlashMode.off;
  double _zoom = 1, _minZoom = 1, _maxZoom = 1, _baseZoom = 1;
  bool _busy = false;
  bool _live = false;
  File? _lastPhoto;
  Offset? _focusPoint;
  Timer? _focusTimer;

  // Mulai di nilai 1 supaya overlay putih tidak terlihat saat idle
  late final AnimationController _shutter = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 220),
    value: 1,
  );
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 800),
  )..repeat(reverse: true);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _init();
    _refreshLast();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _focusTimer?.cancel();
    _shutter.dispose();
    _pulse.dispose();
    _controller?.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive) {
      final c = _controller;
      _controller = null;
      c?.dispose();
      if (mounted) setState(() {});
    } else if (state == AppLifecycleState.resumed &&
        _controller == null &&
        _cameras.isNotEmpty) {
      _startCamera(_camIndex);
    }
  }

  Future<void> _init() async {
    try {
      _cameras = await availableCameras();
    } catch (e) {
      _toast('Gagal mengambil daftar kamera: $e');
      return;
    }
    if (_cameras.isEmpty) {
      _toast('Kamera tidak ditemukan');
      return;
    }
    await _startCamera(_camIndex);
  }

  Future<void> _startCamera(int index) async {
    final old = _controller;
    if (mounted) setState(() => _controller = null);
    await old?.dispose();

    final c = CameraController(
      _cameras[index],
      ResolutionPreset.max, // resolusi tertinggi, nanti dikompres ke HD
      enableAudio: false,
      imageFormatGroup: ImageFormatGroup.jpeg,
    );
    try {
      await c.initialize();
      _minZoom = await c.getMinZoomLevel();
      _maxZoom = await c.getMaxZoomLevel();
      _zoom = _minZoom;
      _baseZoom = _minZoom;
      try {
        await c.setFlashMode(_flash);
      } catch (_) {}
    } catch (e) {
      _toast('Gagal membuka kamera: $e');
      return;
    }
    if (!mounted) {
      c.dispose();
      return;
    }
    setState(() => _controller = c);
  }

  Future<void> _takePhoto() async {
    final c = _controller;
    if (c == null || !c.value.isInitialized || _busy) return;
    setState(() => _busy = true);
    _shutter.forward(from: 0);
    try {
      final raw = await c.takePicture();
      final file = await PhotoStore.saveCompressed(raw.path);
      if (mounted) setState(() => _lastPhoto = file);
    } catch (e) {
      _toast('Gagal ambil foto: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Live burst: tahan tombol shutter untuk mengambil beberapa frame berurutan.
  Future<void> _liveBurst({int frames = 5}) async {
    if (_live || _controller == null) return;
    setState(() => _live = true);
    for (var i = 0; i < frames; i++) {
      await _takePhoto();
    }
    if (mounted) setState(() => _live = false);
    _toast('Live burst: $frames foto tersimpan');
  }

  Future<void> _toggleFlash() async {
    final next = switch (_flash) {
      FlashMode.off => FlashMode.auto,
      FlashMode.auto => FlashMode.always,
      _ => FlashMode.off,
    };
    try {
      await _controller?.setFlashMode(next);
      if (mounted) setState(() => _flash = next);
    } catch (_) {}
  }

  IconData get _flashIcon => switch (_flash) {
        FlashMode.auto => Icons.flash_auto,
        FlashMode.always => Icons.flash_on,
        _ => Icons.flash_off,
      };

  void _switchCamera() {
    if (_cameras.length < 2) return;
    _camIndex = (_camIndex + 1) % _cameras.length;
    _startCamera(_camIndex);
  }

  Future<void> _tapFocus(TapUpDetails d, Size size) async {
    final c = _controller;
    if (c == null) return;
    final pt = Offset(
      d.localPosition.dx / size.width,
      d.localPosition.dy / size.height,
    );
    try {
      await c.setFocusPoint(pt);
      await c.setExposurePoint(pt);
    } catch (_) {}
    if (!mounted) return;
    setState(() => _focusPoint = d.localPosition);
    _focusTimer?.cancel();
    _focusTimer = Timer(const Duration(milliseconds: 900), () {
      if (mounted) setState(() => _focusPoint = null);
    });
  }

  Future<void> _onScale(ScaleUpdateDetails d) async {
    final z = (_baseZoom * d.scale).clamp(_minZoom, _maxZoom).toDouble();
    if ((z - _zoom).abs() < 0.01) return;
    _zoom = z;
    try {
      await _controller?.setZoomLevel(z);
    } catch (_) {}
    if (mounted) setState(() {});
  }

  Future<void> _refreshLast() async {
    final list = await PhotoStore.list();
    if (mounted) setState(() => _lastPhoto = list.isEmpty ? null : list.first);
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(msg), duration: const Duration(seconds: 2)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = _controller;
    if (c == null || !c.value.isInitialized) {
      return const Scaffold(
        backgroundColor: Colors.black,
        body: Center(child: CircularProgressIndicator()),
      );
    }

    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: [
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapUp: (d) => _tapFocus(d, MediaQuery.sizeOf(context)),
            onScaleStart: (_) => _baseZoom = _zoom,
            onScaleUpdate: _onScale,
            child: Center(
              child: AspectRatio(
                aspectRatio: 1 / c.value.aspectRatio,
                child: CameraPreview(c),
              ),
            ),
          ),

          // Efek kilat shutter
          IgnorePointer(
            child: FadeTransition(
              opacity: Tween<double>(begin: 0.8, end: 0).animate(_shutter),
              child: Container(color: Colors.white),
            ),
          ),

          // Kotak fokus
          if (_focusPoint != null)
            Positioned(
              left: _focusPoint!.dx - 35,
              top: _focusPoint!.dy - 35,
              child: IgnorePointer(
                child: Container(
                  width: 70,
                  height: 70,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(color: Colors.yellowAccent, width: 2),
                  ),
                ),
              ),
            ),

          // Top bar
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: SafeArea(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Row(
                  children: [
                    IconButton(
                      onPressed: _toggleFlash,
                      icon: Icon(_flashIcon, color: Colors.white),
                    ),
                    const Spacer(),
                    if (_live)
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(
                          color: Colors.redAccent,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: const Text('LIVE',
                            style: TextStyle(fontWeight: FontWeight.bold)),
                      ),
                    const Spacer(),
                    Text('${_zoom.toStringAsFixed(1)}x',
                        style: const TextStyle(color: Colors.white70)),
                  ],
                ),
              ),
            ),
          ),

          // Bottom bar
          Positioned(
            bottom: 0,
            left: 0,
            right: 0,
            child: SafeArea(
              child: Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text('Tap: foto  •  Tahan: live burst',
                        style: TextStyle(color: Colors.white70, fontSize: 12)),
                    const SizedBox(height: 12),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                      children: [
                        _thumb(),
                        _shutterButton(),
                        IconButton(
                          onPressed: _switchCamera,
                          icon: const Icon(Icons.cameraswitch,
                              color: Colors.white, size: 32),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _thumb() => GestureDetector(
        onTap: () async {
          await Navigator.push(context,
              MaterialPageRoute(builder: (_) => const GalleryScreen()));
          _refreshLast();
        },
        child: Container(
          width: 52,
          height: 52,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: Colors.white, width: 2),
            image: _lastPhoto == null
                ? null
                : DecorationImage(
                    image: FileImage(_lastPhoto!), fit: BoxFit.cover),
          ),
          child: _lastPhoto == null
              ? const Icon(Icons.photo_library_outlined, color: Colors.white)
              : null,
        ),
      );

  Widget _shutterButton() => GestureDetector(
        onTap: _takePhoto,
        onLongPress: _liveBurst,
        child: AnimatedBuilder(
          animation: _pulse,
          builder: (_, __) => Transform.scale(
            scale: _live ? 1 + _pulse.value * 0.08 : 1,
            child: Container(
              width: 80,
              height: 80,
              padding: const EdgeInsets.all(6),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: Colors.white, width: 4),
              ),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: _live ? Colors.redAccent : Colors.white,
                ),
              ),
            ),
          ),
        ),
      );
}
