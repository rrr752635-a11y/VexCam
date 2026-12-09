import 'dart:async';
import 'dart:io';

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';

import '../config.dart';
import 'package:permission_handler/permission_handler.dart';

import '../services/photo_store.dart';
import 'gallery_screen.dart';

enum CamMode { foto, video }

const _bwMatrix = <double>[
  0.2126, 0.7152, 0.0722, 0, 0,
  0.2126, 0.7152, 0.0722, 0, 0,
  0.2126, 0.7152, 0.0722, 0, 0,
  0, 0, 0, 1, 0,
];

const _warmMatrix = <double>[
  1.1, 0, 0, 0, 0,
  0, 1.0, 0, 0, 0,
  0, 0, 0.9, 0, 0,
  0, 0, 0, 1, 0,
];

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

  CamMode _mode = CamMode.foto;
  PhotoQuality _quality = PhotoQuality.standar;
  PhotoFilter _filter = PhotoFilter.normal;
  bool _watermark = true;
  bool _grid = false;
  int _timerSec = 0;

  int _countdown = 0;
  bool _busy = false, _live = false, _recording = false;
  String? _error;
  int _processing = 0;
  File? _lastPhoto;
  Offset? _focusPoint;
  Timer? _focusTimer;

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

  ResolutionPreset get _videoPreset => switch (_quality) {
        PhotoQuality.hemat => ResolutionPreset.low,
        PhotoQuality.standar => ResolutionPreset.medium,
        PhotoQuality.hd => ResolutionPreset.high,
      };

  List<double>? get _filterMatrix => switch (_filter) {
        PhotoFilter.normal => null,
        PhotoFilter.bw => _bwMatrix,
        PhotoFilter.hangat => _warmMatrix,
      };

  Future<void> _init() async {
    if (mounted && _error != null) setState(() => _error = null);
    final cam = await Permission.camera.request();
    if (!cam.isGranted) {
      if (mounted) {
        setState(() => _error =
            'Izin kamera belum diberikan. Izinkan di pengaturan HP, lalu tekan Coba lagi.');
      }
      return;
    }
    try {
      _cameras = await availableCameras();
    } catch (e) {
      if (mounted) setState(() => _error = 'Gagal membaca kamera: $e');
      return;
    }
    if (_cameras.isEmpty) {
      if (mounted) setState(() => _error = 'Kamera tidak ditemukan');
      return;
    }
    await _startCamera(_camIndex);
  }

  Future<void> _startCamera(int index) async {
    final old = _controller;
    if (mounted) setState(() => _controller = null);
    await old?.dispose();

    final isVideo = _mode == CamMode.video;
    final presets = isVideo
        ? [_videoPreset, ResolutionPreset.high]
        : [ResolutionPreset.ultraHigh, ResolutionPreset.veryHigh, ResolutionPreset.high];

    CameraController? c;
    Object? lastError;
    for (final preset in presets) {
      final ctrl = CameraController(
        _cameras[index],
        preset,
        enableAudio: isVideo,
        imageFormatGroup: ImageFormatGroup.jpeg,
      );
      try {
        await ctrl.initialize();
        c = ctrl;
        break;
      } catch (e) {
        lastError = e;
        await ctrl.dispose();
      }
    }

    final ready = c;
    if (ready == null) {
      if (mounted) setState(() => _error = 'Gagal membuka kamera: $lastError');
      return;
    }
    try {
      _minZoom = await ready.getMinZoomLevel();
      _maxZoom = await ready.getMaxZoomLevel();
      _zoom = _minZoom;
      _baseZoom = _minZoom;
      await ready.setFlashMode(_flash);
    } catch (_) {}

    if (!mounted) {
      ready.dispose();
      return;
    }
    setState(() {
      _controller = ready;
      _error = null;
    });
  }

  Future<void> _setMode(CamMode m) async {
    if (_recording || _mode == m) return;
    if (m == CamMode.video) await Permission.microphone.request();
    if (!mounted) return;
    setState(() => _mode = m);
    _startCamera(_camIndex);
  }

  void _onShutterTap() {
    if (_mode == CamMode.video) {
      _recording ? _stopVideo() : _startVideo();
    } else {
      _withTimer(_takePhoto);
    }
  }

  /// Jalankan aksi setelah hitung mundur sesuai timer.
  Future<void> _withTimer(Future<void> Function() action) async {
    if (_countdown > 0) return;
    for (var i = _timerSec; i > 0; i--) {
      if (!mounted) return;
      setState(() => _countdown = i);
      await Future.delayed(const Duration(seconds: 1));
    }
    if (mounted) setState(() => _countdown = 0);
    await action();
  }

  Future<void> _takePhoto() async {
    final c = _controller;
    if (c == null || !c.value.isInitialized || _busy) return;
    setState(() => _busy = true);
    _shutter.forward(from: 0);
    try {
      final raw = await c.takePicture();
      // Proses foto di belakang layar supaya shutter cepat siap lagi
      unawaited(_finishPhoto(raw.path));
    } catch (e) {
      _toast('Gagal ambil foto: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _finishPhoto(String rawPath) async {
    if (mounted) setState(() => _processing++);
    try {
      final file = await PhotoStore.savePhoto(
        rawPath,
        quality: _quality,
        filter: _filter,
        watermark: _watermark,
        text: AppConfig.watermarkText,
      );
      if (mounted) setState(() => _lastPhoto = file);
    } catch (e) {
      _toast('Gagal simpan foto: $e');
    } finally {
      if (mounted) setState(() => _processing--);
    }
  }

  /// Live burst: tahan tombol shutter untuk 5 foto berurutan.
  Future<void> _liveBurst({int frames = 5}) async {
    if (_live || _controller == null) return;
    setState(() => _live = true);
    for (var i = 0; i < frames; i++) {
      await _takePhoto();
    }
    if (mounted) setState(() => _live = false);
    _toast('Live burst: $frames foto tersimpan');
  }

  Future<void> _startVideo() async {
    final c = _controller;
    if (c == null || _recording) return;
    try {
      await c.startVideoRecording();
      if (mounted) setState(() => _recording = true);
    } catch (e) {
      _toast('Gagal mulai rekam: $e');
    }
  }

  Future<void> _stopVideo() async {
    final c = _controller;
    if (c == null || !_recording) return;
    try {
      final x = await c.stopVideoRecording();
      final f = await PhotoStore.saveVideo(x.path);
      if (mounted) {
        setState(() {
          _recording = false;
          _lastPhoto = f;
        });
      }
      _toast('Video tersimpan');
    } catch (e) {
      if (mounted) setState(() => _recording = false);
      _toast('Gagal simpan video: $e');
    }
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
    if (_cameras.length < 2 || _recording) return;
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

  void _openSettings() {
    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF141414),
      builder: (_) => StatefulBuilder(
        builder: (ctx, setSheet) {
          void change(VoidCallback fn) {
            setState(fn);
            setSheet(() {});
          }

          return SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _sectionTitle('Kualitas'),
                  Wrap(spacing: 8, children: [
                    for (final q in PhotoQuality.values)
                      ChoiceChip(
                        label: Text(q.label),
                        selected: _quality == q,
                        onSelected: (_) {
                          change(() => _quality = q);
                          if (_mode == CamMode.video) _startCamera(_camIndex);
                        },
                      ),
                  ]),
                  _sectionTitle('Filter'),
                  Wrap(spacing: 8, children: [
                    for (final f in PhotoFilter.values)
                      ChoiceChip(
                        label: Text(f.label),
                        selected: _filter == f,
                        onSelected: (_) => change(() => _filter = f),
                      ),
                  ]),
                  _sectionTitle('Timer'),
                  Wrap(spacing: 8, children: [
                    for (final t in [0, 3, 10])
                      ChoiceChip(
                        label: Text(t == 0 ? 'Mati' : '${t} detik'),
                        selected: _timerSec == t,
                        onSelected: (_) => change(() => _timerSec = t),
                      ),
                  ]),
                  const SizedBox(height: 8),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text('Watermark ${AppConfig.watermarkText}'),
                    value: _watermark,
                    onChanged: (v) => change(() => _watermark = v),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Garis bantu (grid)'),
                    value: _grid,
                    onChanged: (v) => change(() => _grid = v),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _sectionTitle(String t) => Padding(
        padding: const EdgeInsets.only(top: 12, bottom: 8),
        child: Text(t,
            style: const TextStyle(
                fontWeight: FontWeight.bold, color: Colors.white70)),
      );

  @override
  Widget build(BuildContext context) {
    final c = _controller;
    if (c == null || !c.value.isInitialized) {
      return Scaffold(
        backgroundColor: Colors.black,
        body: Center(
          child: _error == null
              ? const CircularProgressIndicator()
              : Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(_error!, textAlign: TextAlign.center),
                      const SizedBox(height: 16),
                      FilledButton(
                        onPressed: _init,
                        child: const Text('Coba lagi'),
                      ),
                    ],
                  ),
                ),
        ),
      );
    }

    final preview = CameraPreview(c);
    final matrix = _filterMatrix;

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
                child: matrix == null
                    ? preview
                    : ColorFiltered(
                        colorFilter: ColorFilter.matrix(matrix),
                        child: preview,
                      ),
              ),
            ),
          ),

          if (_grid)
            Positioned.fill(
              child: IgnorePointer(
                child: CustomPaint(painter: _GridPainter()),
              ),
            ),

          IgnorePointer(
            child: FadeTransition(
              opacity: Tween<double>(begin: 0.8, end: 0).animate(_shutter),
              child: Container(color: Colors.white),
            ),
          ),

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

          if (_countdown > 0)
            Center(
              child: IgnorePointer(
                child: Text('$_countdown',
                    style: const TextStyle(
                        fontSize: 96,
                        fontWeight: FontWeight.bold,
                        color: Colors.white)),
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
                    if (_live || _recording)
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(
                          color: Colors.redAccent,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(_recording ? 'REC' : 'LIVE',
                            style: const TextStyle(
                                fontWeight: FontWeight.bold)),
                      ),
                    const Spacer(),
                    if (_processing > 0)
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: Text('Memproses $_processing',
                            style: const TextStyle(
                                color: Colors.white70, fontSize: 12)),
                      ),
                    Text('${_zoom.toStringAsFixed(1)}x',
                        style: const TextStyle(color: Colors.white70)),
                    IconButton(
                      onPressed: _openSettings,
                      icon: const Icon(Icons.tune, color: Colors.white),
                    ),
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
                padding: const EdgeInsets.only(bottom: 12),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _modePills(),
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

  Widget _modePills() => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final m in CamMode.values)
            GestureDetector(
              onTap: () => _setMode(m),
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                child: Text(
                  m == CamMode.foto ? 'FOTO' : 'VIDEO',
                  style: TextStyle(
                    color: _mode == m ? Colors.yellowAccent : Colors.white70,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ),
        ],
      );

  Widget _thumb() {
    final isVid = _lastPhoto?.path.endsWith('.mp4') ?? false;
    final showImage = _lastPhoto != null && !isVid;
    return GestureDetector(
      onTap: () async {
        await Navigator.push(
            context, MaterialPageRoute(builder: (_) => const GalleryScreen()));
        _refreshLast();
      },
      child: Container(
        width: 52,
        height: 52,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: Colors.white, width: 2),
          image: showImage
              ? DecorationImage(
                  image: FileImage(_lastPhoto!), fit: BoxFit.cover)
              : null,
        ),
        child: showImage
            ? null
            : Icon(isVid ? Icons.videocam : Icons.photo_library_outlined,
                color: Colors.white),
      ),
    );
  }

  Widget _shutterButton() {
    final active = _live || _recording;
    return GestureDetector(
      onTap: _onShutterTap,
      onLongPress: _mode == CamMode.foto ? _liveBurst : null,
      child: AnimatedBuilder(
        animation: _pulse,
        builder: (_, __) => Transform.scale(
          scale: active ? 1 + _pulse.value * 0.08 : 1,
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
                color: active ? Colors.redAccent : Colors.white,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _GridPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Colors.white54
      ..strokeWidth = 1;
    for (var i = 1; i < 3; i++) {
      final x = size.width * i / 3;
      final y = size.height * i / 3;
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), paint);
      canvas.drawLine(Offset(0, y), Offset(size.width, y), paint);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
