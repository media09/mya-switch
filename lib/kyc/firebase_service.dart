import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_storage/firebase_storage.dart';

class FirebaseService {
  final FirebaseStorage _storage = FirebaseStorage.instance;
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  Future<void> _uploadWithRetry(
    Reference reference,
    File file,
    void Function(int bytesTransferred) onProgress,
  ) async {
    const retryableCodes = {
      'unknown',
      'retry-limit-exceeded',
      'network-request-failed',
    };
    for (var attempt = 0; attempt < 3; attempt++) {
      try {
        final task = reference.putFile(file);
        final subscription = task.snapshotEvents.listen(
          (snapshot) => onProgress(snapshot.bytesTransferred),
          onError: (_) {},
        );
        try {
          await task;
          return;
        } finally {
          await subscription.cancel();
        }
      } on FirebaseException catch (error) {
        if (!retryableCodes.contains(error.code) || attempt == 2) rethrow;
        await Future.delayed(Duration(milliseconds: 500 * (1 << attempt)));
      }
    }
  }

  Future<void> submitKYCData({
    required Map<String, String> userInfo,
    required File frontImage,
    required File backImage,
    required File selfieVideo,
    void Function(double progress)? onProgress,
  }) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      throw Exception('User not authenticated');
    }

    final timestamp = DateTime.now().millisecondsSinceEpoch;
    final frontRef = _storage.ref().child('kyc_docs/${timestamp}_front.jpg');
    final backRef = _storage.ref().child('kyc_docs/${timestamp}_back.jpg');
    final videoRef = _storage.ref().child('kyc_videos/${timestamp}_video.mp4');
    final uploadedRefs = <Reference>[];

    final files = [frontImage, backImage, selfieVideo];
    final fileSizes = await Future.wait(files.map((file) => file.length()));
    final totalBytes = fileSizes.fold<int>(0, (sum, size) => sum + size);
    final transferred = List<int>.filled(files.length, 0);
    void reportProgress(int index, int bytes) {
      transferred[index] = bytes;
      if (totalBytes > 0) {
        final completed = transferred.fold<int>(0, (sum, value) => sum + value);
        onProgress?.call((completed / totalBytes).clamp(0.0, 1.0).toDouble());
      }
    }

    List<String> urls;
    try {
      // Upload the three independent files concurrently to reduce waiting time.
      uploadedRefs.addAll([frontRef, backRef, videoRef]);
      await Future.wait([
        _uploadWithRetry(frontRef, frontImage, (bytes) => reportProgress(0, bytes)),
        _uploadWithRetry(backRef, backImage, (bytes) => reportProgress(1, bytes)),
        _uploadWithRetry(videoRef, selfieVideo, (bytes) => reportProgress(2, bytes)),
      ]);
      urls = await Future.wait([
        frontRef.getDownloadURL(),
        backRef.getDownloadURL(),
        videoRef.getDownloadURL(),
      ]);
    } catch (_) {
      // Clean up only when the upload/URL phase itself failed. A Firestore
      // commit can have an ambiguous network result, so never delete files
      // after attempting that commit.
      await Future.wait(uploadedRefs.map((ref) async {
        try {
          await ref.delete();
        } catch (_) {
          // Best-effort cleanup; preserve the original failure.
        }
      }));
      rethrow;
    }

    // Keep the existing collections and fields; write both status records atomically.
    final submissionRef = _firestore.collection('kyc_submissions').doc();
    final batch = _firestore.batch();
    batch.set(submissionRef, {
      'user_id': user.uid,
      ...userInfo,
      'frontDocumentUrl': urls[0],
      'backDocumentUrl': urls[1],
      'selfieVideoUrl': urls[2],
      'timestamp': FieldValue.serverTimestamp(),
      'kycstatus': 'pending',
    });
    batch.set(
      _firestore.collection('users').doc(user.uid),
      {'kycstatus': 'pending'},
      SetOptions(merge: true),
    );
    await batch.commit();
  }
}
