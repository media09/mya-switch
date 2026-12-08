import 'dart:io';
import 'dart:async';
import 'package:camera/camera.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:google_mlkit_face_detection/google_mlkit_face_detection.dart';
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
          enableTracking: true,
          enableLandmarks: true,
          performanceMode: FaceDetectorMode.fast,
        ),
      );
      _setupCamera();
    }
  }


Future<void> _setupCamera() async {
  final cameras = await availableCameras();
  final frontCamera = cameras.firstWhere(
    (cam) => cam.lensDirection == CameraLensDirection.front,
  );

  _controller = CameraController(frontCamera, ResolutionPreset.medium);
  _initController = _controller!.initialize();
  await _initController;

  // ✅ Start timeout countdown
  _startLivenessTimer();

  // ✅ Start image stream
  await _controller!.startImageStream(_processCameraImage);

  setState(() {});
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

  await _faceDetector.close();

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




Future<void> _processCameraImage(CameraImage image) async {
  if (_isProcessingFrame ||
      _timedOut ||
      _currentActionIndex >= _actions.length ||
      !_controller!.value.isInitialized) return;

  _isProcessingFrame = true;

  try {
    final camera = _controller!.description;

    final bytesBuilder = BytesBuilder(copy: false);
    for (final Plane plane in image.planes) {
      bytesBuilder.add(plane.bytes);
    }
    final Uint8List bytes = bytesBuilder.takeBytes();

    final rotation =
        InputImageRotationValue.fromRawValue(camera.sensorOrientation) ??
            InputImageRotation.rotation0deg;

    final format = Platform.isAndroid
        ? InputImageFormat.nv21
        : InputImageFormat.bgra8888;

    final inputImage = InputImage.fromBytes(
      bytes: bytes,
      metadata: InputImageMetadata(
        size: Size(image.width.toDouble(), image.height.toDouble()),
        rotation: rotation,
        format: format,
        bytesPerRow: image.width, // safe value
      ),
    );

    final faces = await _faceDetector.processImage(inputImage);
    if (!mounted) return;

    final hasFace = faces.isNotEmpty;
    if (hasFace != _faceDetected) {
      setState(() => _faceDetected = hasFace);
    }

    if (!hasFace) return;

    final face = faces.first;

if (!_baselineCaptured && _isHeadNeutral(face)) {
  _baseRotX = face.headEulerAngleX!;
  _baseRotY = face.headEulerAngleY!;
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

    bool detected = false;

    switch (_actions[_currentActionIndex]) {
      case LivenessAction.left:
        detected = (face.headEulerAngleY! - _baseRotY!) > 8;
        break;
      case LivenessAction.right:
        detected = (_baseRotY! - face.headEulerAngleY!) > 8;
        break;
     case LivenessAction.up:
  detected = (face.headEulerAngleX! - _baseRotX!) > 5;   // ✅ FIXED
  break;

case LivenessAction.down:
  detected = (_baseRotX! - face.headEulerAngleX!) > 5;  // ✅ FIXED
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
  if (_livenessCompleted || !_controller!.value.isInitialized) return;
  _livenessTimer?.cancel();
  _livenessCompleted = true;

  setState(() {
    _showCameraPreview = false; // ✅ STOP preview immediately
  });

  await _controller!.stopImageStream();
  await _controller!.dispose();
  _controller = null;

  final cameras = await availableCameras();
  final frontCamera = cameras.firstWhere(
    (cam) => cam.lensDirection == CameraLensDirection.front,
  );

  final newController = CameraController(
    frontCamera,
    ResolutionPreset.medium,
    enableAudio: false,
  );

  await newController.initialize();
  await newController.startVideoRecording();
  await Future.delayed(const Duration(seconds: 3));
  final recordedFile = await newController.stopVideoRecording();

  await newController.dispose();

  if (!mounted) return;

  setState(() {
    _videoFile = File(recordedFile.path);
  });

  await FirebaseFirestore.instance
      .collection('kyc')
      .doc(_user!.uid)
      .set({
    'step': 4,
    'selfieVideoReady': true,
    'livenessPassed': true,
    'updatedAt': FieldValue.serverTimestamp(),
  }, SetOptions(merge: true));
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
  _controller?.dispose();
  _faceDetector.close();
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
                borderRadius: BorderRadius.circular(12),
              ),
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


                                Container(
                                  color: _faceDetected
                                      ? Colors.black.withOpacity(0.25)
                                      : Colors.black.withOpacity(0.55),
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