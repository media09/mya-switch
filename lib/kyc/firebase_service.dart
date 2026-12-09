import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_storage/firebase_storage.dart';

class FirebaseService {
  final FirebaseStorage _storage = FirebaseStorage.instance;
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  Future<void> submitKYCData({
    required Map<String, String> userInfo,
    required File frontImage,
    required File backImage,
    required File selfieVideo,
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

    try {
      // Upload the three independent files concurrently to reduce waiting time.
      final uploadResults = await Future.wait([
        frontRef.putFile(frontImage),
        backRef.putFile(backImage),
        videoRef.putFile(selfieVideo),
      ]);
      uploadedRefs.addAll([frontRef, backRef, videoRef]);

      final urls = await Future.wait([
        frontRef.getDownloadURL(),
        backRef.getDownloadURL(),
        videoRef.getDownloadURL(),
      ]);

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
    } on FirebaseException {
      // Remove only files created by this failed attempt; never touch older KYC files.
      await Future.wait(uploadedRefs.map((ref) async {
        try {
          await ref.delete();
        } catch (_) {
          // Best-effort cleanup; preserve the original upload/Firestore error.
        }
      }));
      rethrow;
    } catch (_) {
      await Future.wait(uploadedRefs.map((ref) async {
        try {
          await ref.delete();
        } catch (_) {}
      }));
      rethrow;
    }
  }
}
