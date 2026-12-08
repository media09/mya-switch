import 'dart:io';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:firebase_auth/firebase_auth.dart';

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

  try {
    // Upload front image
    final frontRef = _storage.ref().child('kyc_docs/${timestamp}_front.jpg');
    final frontUploadTask = frontRef.putFile(frontImage);
    await frontUploadTask; // wait for upload to complete
    final frontImageUrl = await frontRef.getDownloadURL();

    // Upload back image
    final backRef = _storage.ref().child('kyc_docs/${timestamp}_back.jpg');
    final backUploadTask = backRef.putFile(backImage);
    await backUploadTask; // wait for upload to complete
    final backImageUrl = await backRef.getDownloadURL();

    // Upload selfie video
    final videoRef = _storage.ref().child('kyc_videos/${timestamp}_video.mp4');
    final videoUploadTask = videoRef.putFile(selfieVideo);
    await videoUploadTask; // wait for upload to complete
    final videoUrl = await videoRef.getDownloadURL();

    // Save all data to Firestore
await _firestore.collection('kyc_submissions').add({
  'user_id': user.uid,
  ...userInfo,
  'frontDocumentUrl': frontImageUrl,
  'backDocumentUrl': backImageUrl,
  'selfieVideoUrl': videoUrl,
  'timestamp': FieldValue.serverTimestamp(),
  'kycstatus': 'pending',
});

// ✅ Also update user's main profile
await _firestore.collection('users').doc(user.uid).set({
  'kycstatus': 'pending',
}, SetOptions(merge: true));


    print('KYC submission successful for userId: ${user.uid}');
  } on FirebaseException catch (e) {
    print('FirebaseException during KYC submission: ${e.code} - ${e.message}');
    rethrow;
  } catch (e) {
    print('Unexpected error during KYC submission: $e');
    rethrow;
  }
}

}
