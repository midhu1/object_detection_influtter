import 'package:flutter/material.dart';
import 'package:camera/camera.dart';
import 'package:yolo_app/detection.dart';


void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final cameras = await availableCameras();
  runApp(MyApp(cameras: cameras));
}

class MyApp extends StatelessWidget {
  final List<CameraDescription> cameras;
  const MyApp({required this.cameras, super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'YOLOv5 TFLite Real-Time + File',
      theme: ThemeData(primarySwatch: Colors.blue),
      home: YoloCameraAndFile(cameras: cameras),
    );
  }
}
