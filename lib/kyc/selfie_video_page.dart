import 'dart:io';
import 'dart:async';
import 'package:camera/camera.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:google_mlkit_face_detection/google_mlkit_face_detection.dart';
import 'package:permission_handler/permission_handler.dart';
import 'review_and_submit_screen.dart';
import 'dart:typed_data';


enum LivenessAction { left, right, up, down }

class SelfieVideoPage extends StatefulWidget {
  final Map<String, String> kycData;
  final File frontImage;
  final File backImage;

  const SelfieVideoPage({
    super.key,
    required this.kycData,
    required this.frontImage,
    required this.backImage,
  });

  @override
  State<SelfieVideoPage> createState() => _SelfieVideoPageState();
}

class _SelfieVideoPageState extends State<SelfieVideoPage> {
  final List<LivenessAction> _actions = [
    LivenessAction.left,
    LivenessAction.right,
    LivenessAction.up,
    LivenessAction.down,
  ];

  late FaceDetector _faceDetector;
  CameraController? _controller;
  late Future<void> _initController;

  bool _isProcessingFrame = false;
  DateTime _lastFrameProcessed = DateTime.fromMillisecondsSinceEpoch(0);
  static const Duration _frameInterval = Duration(milliseconds: 120);
  bool _faceDetected = false;
  bool _baselineCaptured = false;
  bool _actionLocked = false;
  bool _livenessCompleted = false;
  bool _showCameraPreview = true;
  bool _mustReturnToCenter = false;
  Timer? _livenessTimer;
static const int _livenessTimeoutSeconds = 180;
bool _timedOut = false;




  double? _baseRotX;
  double? _baseRotY;

  int _currentActionIndex = 0;
  File? _videoFile;
  User? _user;

  double get _progress =>
      _actions.isEmpty ? 0 : _currentActionIndex / _actions.length;

  String get _instructionText {
    if (_currentActionIndex >= _actions.length) {
      return tr('liveness_completed');
    }
    switch (_actions[_currentActionIndex]) {
      case LivenessAction.left:
        return tr('turn_head_left');
      case LivenessAction.right:
        return tr('turn_head_right');
      case LivenessAction.up:
        return tr('look_up');
      case LivenessAction.down:
        return tr('look_down');
    }
  }

  @override
  void initState() {
    super.initState();
    _user = FirebaseAuth.instance.currentUser;

    if (_user == null) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => Navigator.of(context).pushReplacementNamed('/login'),
      );
    } else {
      _faceDetector = FaceDetector(
        options: FaceDetectorOptions(
          enableTracking: false,
          enableLandmarks: false,
          performanceMode: FaceDetectorMode.fast,
        ),
      );
      _setupCamera();
    }
  }


Future<void> _setupCamera() async {
  try {
    // Request microphone access explicitly before creating an audio-enabled camera.
    final microphoneStatus = await Permission.microphone.request();
    if (!microphoneStatus.isGranted) {
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text(tr('microphone_permission_required')),
          content: Text(tr('microphone_permission_message')),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: Text(tr('cancel')),
            ),
            if (microphoneStatus.isPermanentlyDenied)
              TextButton(
                onPressed: () {
                  Navigator.of(dialogContext).pop();
                  openAppSettings();
                },
                child: Text(tr('open_settings')),
              ),
          ],
        ),
      );
      return;
    }

    final cameras = await availableCameras();
    final frontCamera = cameras.firstWhere(
      (cam) => cam.lensDirection == CameraLensDirection.front,
    );
    _controller = CameraController(frontCamera, ResolutionPreset.medium, enableAudio: true);
    _initController = _controller!.initialize();
    await _initController;
    if (!mounted) return;

  // ✅ Start timeout countdown
  _startLivenessTimer();

  // ✅ Start image stream
    await _controller!.startImageStream(_processCameraImage);
    if (mounted) setState(() {});
  } catch (e) {
    debugPrint('KYC camera initialization failed: $e');
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(tr('initializing_camera'))),
      );
    }
  }
}

void _startLivenessTimer() {
  _livenessTimer?.cancel();

  _livenessTimer = Timer(
    const Duration(seconds: _livenessTimeoutSeconds),
    () {
      if (!_livenessCompleted && mounted) {
        _handleTimeout();
      }
    },
  );
}


Future<void> _handleTimeout() async {
  _timedOut = true;

  try {
    if (_controller != null) {
      if (_controller!.value.isStreamingImages) {
        await _controller!.stopImageStream();
      }
      await _controller!.dispose();
      _controller = null;
    }
  } catch (_) {}

  if (!mounted) return;

  // 🔔 Show clear message
  await showDialog(
    context: context,
    barrierDismissible: false,
    builder: (_) => AlertDialog(
      title: Text(tr('kyc_timeout_title')),
      content: Text(tr('kyc_timeout_message')),
      actions: [
        TextButton(
          onPressed: () {
            Navigator.of(context).pop();
          },
          child: Text(tr('ok')),
        ),
      ],
    ),
  );

  if (!mounted) return;

  // 🔁 Redirect back
  Navigator.of(context).pop();
}




Uint8List? _convertCameraImage(CameraImage image) {
  if (Platform.isAndroid) {
    if (image.format.group != ImageFormatGroup.yuv420 || image.planes.length < 3) {
      return null;
    }
    final yPlane = image.planes[0];
    final uPlane = image.planes[1];
    final vPlane = image.planes[2];
    final width = image.width;
    final height = image.height;
    final ySize = width * height;
    final output = Uint8List(ySize + (width * height ~/ 2));
    var outputIndex = 0;

    for (var row = 0; row < height; row++) {
      final rowStart = row * yPlane.bytesPerRow;
      for (var col = 0; col < width; col++) {
        output[outputIndex++] = yPlane.bytes[rowStart + col];
      }
    }

    final chromaWidth = (width + 1) ~/ 2;
    final chromaHeight = (height + 1) ~/ 2;
    for (var row = 0; row < chromaHeight; row++) {
      final uStart = row * uPlane.bytesPerRow;
      final vStart = row * vPlane.bytesPerRow;
      for (var col = 0; col < chromaWidth; col++) {
        final uIndex = uStart + col * (uPlane.bytesPerPixel ?? 1);
        final vIndex = vStart + col * (vPlane.bytesPerPixel ?? 1);
        if (outputIndex + 1 < output.length &&
            uIndex < uPlane.bytes.length && vIndex < vPlane.bytes.length) {
          output[outputIndex++] = vPlane.bytes[vIndex];
          output[outputIndex++] = uPlane.bytes[uIndex];
        }
      }
    }
    return output;
  }

  if (Platform.isIOS &&
      image.format.group == ImageFormatGroup.bgra8888 &&
      image.planes.isNotEmpty) {
    return image.planes.first.bytes;
  }
  return null;
}

Future<void> _processCameraImage(CameraImage image) async {
  final controller = _controller;
  if (_isProcessingFrame || _timedOut || _livenessCompleted ||
      _currentActionIndex >= _actions.length ||
      controller == null || !controller.value.isInitialized) return;

  final now = DateTime.now();
  if (now.difference(_lastFrameProcessed) < _frameInterval) return;
  _lastFrameProcessed = now;
  _isProcessingFrame = true;

  try {
    final camera = controller.description;
    final bytes = _convertCameraImage(image);
    if (bytes == null) return;

    final rotation = InputImageRotationValue.fromRawValue(camera.sensorOrientation);
    if (rotation == null) return;
    final format = Platform.isAndroid
        ? InputImageFormat.nv21
        : InputImageFormat.bgra8888;
    final bytesPerRow = Platform.isAndroid
        ? image.width
        : image.planes.first.bytesPerRow;

    final inputImage = InputImage.fromBytes(
      bytes: bytes,
      metadata: InputImageMetadata(
        size: Size(image.width.toDouble(), image.height.toDouble()),
        rotation: rotation,
        format: format,
        bytesPerRow: bytesPerRow,
      ),
    );

    final faces = await _faceDetector.processImage(inputImage);
    if (!mounted || _timedOut || _livenessCompleted) return;

    final hasFace = faces.isNotEmpty;
    if (hasFace != _faceDetected) {
      setState(() => _faceDetected = hasFace);
    }
    if (!hasFace) return;

    final face = faces.first;
    final x = face.headEulerAngleX;
    final y = face.headEulerAngleY;
    if (x == null || y == null) return;

    if (!_baselineCaptured && _isHeadNeutral(face)) {
      _baseRotX = x;
      _baseRotY = y;
      _baselineCaptured = true;
      _mustReturnToCenter = false;
      return;
    }
    _checkLiveness(face);
  } catch (e) {
    debugPrint('Camera frame error: $e');
  } finally {
    _isProcessingFrame = false;
  }
}

bool _isHeadNeutral(Face face) {
  final x = face.headEulerAngleX;
  final y = face.headEulerAngleY;
  if (x == null || y == null) return false;

  return x.abs() < 5 && y.abs() < 5;
}

  void _checkLiveness(Face face) async {
    if (_actionLocked || !_baselineCaptured || _mustReturnToCenter) return;

    final x = face.headEulerAngleX;
    final y = face.headEulerAngleY;
    final baseX = _baseRotX;
    final baseY = _baseRotY;
    if (x == null || y == null || baseX == null || baseY == null) return;

    bool detected = false;
    switch (_actions[_currentActionIndex]) {
      case LivenessAction.left:
        detected = (y - baseY) > 8;
        break;
      case LivenessAction.right:
        detected = (baseY - y) > 8;
        break;
     case LivenessAction.up:
  detected = (x - baseX) > 5;
  break;

case LivenessAction.down:
  detected = (baseX - x) > 5;
  break;

    }

    if (!detected) return;

    _actionLocked = true;
_mustReturnToCenter = true;

setState(() => _currentActionIndex++);

_baselineCaptured = false;
_baseRotX = null;
_baseRotY = null;


    await Future.delayed(const Duration(milliseconds: 500));
    _actionLocked = false;

    if (_currentActionIndex >= _actions.length) {
      await _completeLiveness();
    }
  }

Future<void> _completeLiveness() async {
  final controller = _controller;
  if (_livenessCompleted || controller == null || !controller.value.isInitialized) return;
  _livenessTimer?.cancel();
  _livenessCompleted = true;
  if (mounted) setState(() => _showCameraPreview = false);

  try {
    if (controller.value.isStreamingImages) {
      await controller.stopImageStream();
    }
    await controller.startVideoRecording();
    await Future.delayed(const Duration(seconds: 3));
    final recordedFile = await controller.stopVideoRecording();
    if (!mounted) return;

    setState(() => _videoFile = File(recordedFile.path));
    await FirebaseFirestore.instance.collection('kyc').doc(_user!.uid).set({
      'step': 4,
      'selfieVideoReady': true,
      'livenessPassed': true,
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  } catch (e) {
    // If recording succeeded but only the progress write failed, keep the
    // recorded video available instead of forcing the user through liveness again.
    if (_videoFile == null) {
      _livenessCompleted = false;
      if (mounted) setState(() => _showCameraPreview = true);
    }
    debugPrint('KYC selfie recording/progress update failed: $e');
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(tr('submission_failed'))),
      );
    }
  }
}



  void _goToReviewPage() {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ReviewAndSubmitPage(
          kycData: widget.kycData,
          frontImage: widget.frontImage,
          backImage: widget.backImage,
          selfieVideo: _videoFile!,
        ),
      ),
    );
  }

@override
void dispose() {
  _livenessTimer?.cancel();
  final controller = _controller;
  _controller = null;
  if (controller != null) {
    if (controller.value.isStreamingImages) {
      controller.stopImageStream().whenComplete(controller.dispose);
    } else {
      controller.dispose();
    }
  }
  if (_user != null) _faceDetector.close();
  super.dispose();
}


Widget _buildDirectionArrow() {
  if (_currentActionIndex >= _actions.length) return const SizedBox();

  IconData icon;
  Offset offset;

  switch (_actions[_currentActionIndex]) {
    case LivenessAction.left:
      icon = Icons.arrow_back_ios_new;
      offset = const Offset(-20, 0);
      break;
    case LivenessAction.right:
      icon = Icons.arrow_forward_ios;
      offset = const Offset(20, 0);
      break;
    case LivenessAction.up:
      icon = Icons.arrow_upward;
      offset = const Offset(0, -20);
      break;
    case LivenessAction.down:
      icon = Icons.arrow_downward;
      offset = const Offset(0, 20);
      break;
  }

  return TweenAnimationBuilder<Offset>(
    tween: Tween(begin: Offset.zero, end: offset),
    duration: const Duration(milliseconds: 600),
    curve: Curves.easeInOut,
    builder: (context, value, child) {
      return Transform.translate(
        offset: value,
        child: child,
      );
    },
    onEnd: () {},
    child: Icon(
      icon,
      size: 60,
      color: Colors.orange.withOpacity(0.9),
    ),
  );
}


  @override
  Widget build(BuildContext context) {
    if (_user == null) {
      return const Scaffold(
        backgroundColor: Color(0xFF0A0A0A),
        body: Center(child: CircularProgressIndicator(color: Colors.orange)),
      );
    }

    return Scaffold(
      backgroundColor: const Color(0xFF0A0A0A),
      appBar: AppBar(
        backgroundColor: Colors.orange,
        title: Text(tr('kyc_step_4'), style: const TextStyle(color: Colors.black)),
        iconTheme: const IconThemeData(color: Colors.black),
      ),
      body: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          children: [
            Text(
              tr('record_selfie_video'),
              style: const TextStyle(
                  color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 20),
            Container(
              height: 300,
              decoration: BoxDecoration(
                color: Colors.black,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: Colors.orange.withOpacity(0.35)),
              ),
              clipBehavior: Clip.antiAlias,
              child: _controller != null
                  ? FutureBuilder(
                      future: _initController,
                      builder: (context, snapshot) {
                        if (snapshot.connectionState == ConnectionState.done) {
                          return ClipRRect(
                            borderRadius: BorderRadius.circular(12),
                            child: Stack(
                              alignment: Alignment.center,
                              children: [
                                if (_showCameraPreview && _controller != null)
  CameraPreview(_controller!)
else
  const Center(
    child: Icon(
      Icons.check_circle,
      color: Colors.green,
      size: 80,
    ),
  ),
  Center(
  child: _buildDirectionArrow(),
),


                                SizedBox(
                                  width: 220,
                                  height: 220,
                                  child: CircularProgressIndicator(
                                    value: _progress,
                                    strokeWidth: 6,
                                    backgroundColor: Colors.white24,
                                    valueColor:
                                        const AlwaysStoppedAnimation(Colors.orange),
                                  ),
                                ),
                              ],
                            ),
                          );
                        } else {
                          return const Center(
                            child: CircularProgressIndicator(color: Colors.orange),
                          );
                        }
                      },
                    )
                  : Center(
                      child: Text(
                        tr('initializing_camera'),
                        style: const TextStyle(color: Colors.white),
                      ),
                    ),
            ),
            const SizedBox(height: 16),
            Text(
              _instructionText,
              style: const TextStyle(
                color: Colors.orange,
                fontSize: 16,
                fontWeight: FontWeight.w600,
              ),
              textAlign: TextAlign.center,
            ),
            if (!_faceDetected)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  tr('place_face_inside_circle'),
                  style: const TextStyle(color: Colors.redAccent, fontSize: 13),
                  textAlign: TextAlign.center,
                ),
              ),
            if (_videoFile == null && _currentActionIndex >= _actions.length) ...[
              const SizedBox(height: 20),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: _completeLiveness,
                  icon: const Icon(Icons.videocam),
                  label: Text(tr('record_selfie_video')),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.orange,
                    side: const BorderSide(color: Colors.orange),
                    minimumSize: const Size.fromHeight(48),
                  ),
                ),
              ),
            ],
            if (_videoFile != null) ...[
              const SizedBox(height: 20),
              Text(
                tr('video_recorded'),
                style: const TextStyle(
                    color: Colors.green, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 10),
              ElevatedButton.icon(
                onPressed: _goToReviewPage,
                icon: const Icon(Icons.navigate_next),
                label: Text(tr('review_and_submit')),
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.orange,
                  foregroundColor: Colors.black,
                  minimumSize: const Size.fromHeight(50),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}


// build() _showCameraPreview 