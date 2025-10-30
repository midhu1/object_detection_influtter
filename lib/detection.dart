import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:camera/camera.dart';
import 'package:tflite_flutter/tflite_flutter.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';
import 'package:flutter/services.dart';

class YoloHelper {
  Interpreter? _interpreter;
  List<String>? _labels;

  Future<void> loadModel() async {
    // Enable NNAPI or multi-thread for speed
    final options = InterpreterOptions()..useNnApiForAndroid = true..threads = 4;
    _interpreter = await Interpreter.fromAsset('assets/best_int8.tflite', options: options);
    final String labelsData = await rootBundle.loadString('assets/labels.txt');
    _labels = labelsData.split('\n').where((l) => l.trim().isNotEmpty).toList();
    print('Loaded ${_labels!.length} labels!');
  }

  Future<List<Map<String, dynamic>>> runOnImage(Uint8List bytes) async {
    final image = img.decodeImage(bytes)!;
    final resized = img.copyResize(image, width: 320, height: 320); 
    final input = List.generate(
      320,
      (y) => List.generate(
        320,
        (x) {
          final p = resized.getPixel(x, y);
          return [p.r / 255.0, p.g / 255.0, p.b / 255.0];
        },
      ),
    );
    final output = List.generate(1, (_) => List.generate(300, (_) => List.filled(6, 0.0)));
    _interpreter!.run([input], output);
    final List<Map<String, dynamic>> results = [];
    for (var i = 0; i < 300; i++) {
      final d = output[0][i];
      if (d[4] > 0.25) {
        final idx = d[5].toInt();
        results.add({
          'class': _labels![idx],
          'conf': d[4],
          'box': d.sublist(0, 4),
          'classIdx': idx,
        });
      }
    }
    return results;
  }

  void close() {
    _interpreter?.close();
  }
}

class YoloCameraAndFile extends StatefulWidget {
  final List<CameraDescription> cameras;
  const YoloCameraAndFile({required this.cameras, super.key});

  @override
  State<YoloCameraAndFile> createState() => _YoloCameraAndFileState();
}

class _YoloCameraAndFileState extends State<YoloCameraAndFile> {
  CameraController? _controller;
  final _yolo = YoloHelper();
  String _result = "No detection yet";
  bool _running = false;
  bool _liveMode = true;
  Uint8List? _preview;
  final ImagePicker _picker = ImagePicker();

  // FPS/frame skip control (increase for less lag)
  int _processed = 0;
  static const int _frameSkip = 4;

  @override
  void initState() {
    super.initState();
    startup();
  }

  Future<void> startup() async {
    await _yolo.loadModel();
    // Use lower resolution and YUV format for camera
    _controller = CameraController(
      widget.cameras[0],
      ResolutionPreset.low,
      enableAudio: false,
      imageFormatGroup: ImageFormatGroup.yuv420,
    );
    await _controller!.initialize();
    setState(() {});
    if (_liveMode) _controller!.startImageStream(processImage);
  }

  void processImage(CameraImage image) async {
    if (!_liveMode || _running) return;
    _processed++;
    if (_processed % _frameSkip != 0) return;

    _running = true;
    img.Image? rgb = convertCameraImage(image);
    if (rgb == null) {
      _running = false;
      return;
    }
    img.Image resized = img.copyResize(rgb, width: 320, height: 320); // Match model
    var input = List.generate(320, (y) => List.generate(320, (x) {
      final p = resized.getPixel(x, y);
      return [p.r / 255.0, p.g / 255.0, p.b / 255.0];
    }));
    var output = List.generate(1, (_) => List.generate(300, (_) => List.filled(6, 0.0)));
    _yolo._interpreter!.run([input], output);

    String majorResult = '';
    for (var i = 0; i < 300; i++) {
      final d = output[0][i];
      if (d[4] > 0.25) {
        final idx = d[5].toInt();
        majorResult += "${_yolo._labels![idx]} (${(d[4]*100).toStringAsFixed(1)}%) ";
      }
    }
    setState(() => _result = majorResult.isEmpty ? "No detection" : majorResult);
    _running = false;
  }

  img.Image? convertCameraImage(CameraImage cameraImage) {
    try {
      final int width = cameraImage.width;
      final int height = cameraImage.height;
      final img.Image imgBuffer = img.Image(width: width, height: height);
      final Plane planeY = cameraImage.planes[0];
      final Plane planeU = cameraImage.planes[1];
      final Plane planeV = cameraImage.planes[2];
      final Uint8List bytesY = planeY.bytes;
      final Uint8List bytesU = planeU.bytes;
      final Uint8List bytesV = planeV.bytes;
      var uvRowStride = planeU.bytesPerRow;
      var uvPixelStride = planeU.bytesPerPixel ?? 1;
      for (int y = 0; y < height; y++) {
        for (int x = 0; x < width; x++) {
          final int yIndex = y * planeY.bytesPerRow + x;
          final int uIndex = (y ~/ 2) * uvRowStride + (x ~/ 2) * uvPixelStride;
          final int vIndex = (y ~/ 2) * uvRowStride + (x ~/ 2) * uvPixelStride;
          final int yValue = bytesY[yIndex];
          final int uValue = bytesU[uIndex];
          final int vValue = bytesV[vIndex];
          int r = (yValue + 1.403 * (vValue - 128)).round();
          int g = (yValue - 0.344 * (uValue - 128) - 0.714 * (vValue - 128)).round();
          int b = (yValue + 1.770 * (uValue - 128)).round();
          imgBuffer.setPixelRgba(x, y, r.clamp(0,255), g.clamp(0,255), b.clamp(0,255), 255);
        }
      }
      return imgBuffer;
    } catch (e) {
      print('Error in image format conversion: $e');
      return null;
    }
  }

  Future<void> pickImage() async {
    setState(() { _result = "Detecting..."; });
    final picked = await _picker.pickImage(source: ImageSource.gallery);
    if (picked == null) return;
    final bytes = await File(picked.path).readAsBytes();
    final detections = await _yolo.runOnImage(bytes);
    setState(() {
      _preview = bytes;
      if (detections.isEmpty) _result = "No detection";
      else _result = detections.map((d) => "${d['class']} (${(d['conf']*100).toStringAsFixed(1)}%)").join('\n');
    });
  }

  @override
  void dispose() {
    _controller?.dispose();
    _yolo.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('YOLOv5 TFLite Real-Time + File'),
      actions: [
        Switch(
          value: _liveMode,
          onChanged: (v) async {
            if (_controller == null) return;
            setState(() { _liveMode = v; _result = "Switching..."; });
            if (v) {
              _controller!.startImageStream(processImage);
            } else {
              await _controller!.stopImageStream();
              setState(() { _result = "Live stopped. Use file detection below."; });
            }
            setState(() { _preview = null; });
          },
        ),
        Padding(
          padding: const EdgeInsets.only(right: 18.0),
          child: Center(child: Text(_liveMode ? 'Live' : 'File', style: const TextStyle(fontWeight: FontWeight.bold))),
        )
      ],
    ),
    body: (_controller == null || !_controller!.value.isInitialized)
        ? const Center(child: CircularProgressIndicator())
        : _liveMode
          ? Stack(
              children: [
                CameraPreview(_controller!),
                Positioned(
                  bottom: 80, left: 0, right: 0,
                  child: Center(
                    child: Container(
                      padding: const EdgeInsets.all(14),
                      color: Colors.black87,
                      child: Text(_result, style: const TextStyle(color: Colors.white, fontSize: 17)),
                    ),
                  ),
                ),
              ],
            )
          : Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(20),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    _preview == null
                        ? const Icon(Icons.image, size: 120, color: Colors.grey)
                        : Image.memory(_preview!, height: 300, fit: BoxFit.contain),
                    const SizedBox(height: 24),
                    ElevatedButton(
                      onPressed: pickImage, 
                      child: const Text('Pick Image & Detect'),
                    ),
                    const SizedBox(height: 18),
                    Container(
                      padding: const EdgeInsets.all(14),
                      color: Colors.black87,
                      child: Text(_result, style: const TextStyle(color: Colors.white, fontSize: 17)),
                    ),
                  ],
                ),
              ),
            ),
  );
}
