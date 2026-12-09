import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:easy_localization/easy_localization.dart';


class KycDocumentsPage extends StatefulWidget {
  const KycDocumentsPage({super.key});

  @override
  State<KycDocumentsPage> createState() => _KycDocumentsPageState();
}

class _KycDocumentsPageState extends State<KycDocumentsPage> {
  final _auth = FirebaseAuth.instance;

  @override
  Widget build(BuildContext context) {
    final user = _auth.currentUser;
    if (user == null) {
      // Fallback: if somehow unauthenticated, bounce to /login
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => Navigator.of(context).pushReplacementNamed('/login'),
      );
      return const Scaffold(
        body: Center(child: CircularProgressIndicator(color: Colors.orange)),
      );
    }

    return Scaffold(
      backgroundColor: const Color(0xFF0A0A0A),
      appBar: AppBar(
        backgroundColor: Colors.orange,
title: Text('my_kyc_documents'.tr()),
      ),
      body: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: FirebaseFirestore.instance
            .collection('kyc_submissions')
            .where('user_id', isEqualTo: user.uid)
            .orderBy('timestamp', descending: true)
            .limit(1)
            .snapshots(),
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(
                child: CircularProgressIndicator(color: Colors.orange));
          }
          if (snapshot.hasError) {
            return Center(
              child: Text('error_loading_kyc'.tr(args: [snapshot.error.toString()]),
                style: const TextStyle(color: Colors.redAccent),
                textAlign: TextAlign.center,
              ),
            );
          }
          if (!snapshot.hasData || snapshot.data!.docs.isEmpty) {
            return const _NoKycWidget();
          }

          final doc = snapshot.data!.docs.first;
          final data = doc.data();
final status = (data['kycstatus'] ?? 'not_submitted').toString().toLowerCase().replaceAll(' ', '_');

          return SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _StatusChip(status: status),
                const SizedBox(height: 20),
                _ImageCard(
                  title: 'front_of_id'.tr(),
                  url: data['frontDocumentUrl'],
                ),
                const SizedBox(height: 12),
                _ImageCard(
                  title: 'back_of_id'.tr(),
                  url: data['backDocumentUrl'],
                ),
                const SizedBox(height: 12),
                _VideoCard(url: data['selfieVideoUrl']),
                const SizedBox(height: 24),
                const Divider(color: Colors.white38),
                const SizedBox(height: 12),
                 Text('submitted_info'.tr(),
                  style: TextStyle(
                      color: Colors.orange,
                      fontWeight: FontWeight.bold,
                      fontSize: 16),
                ),
                const SizedBox(height: 8),
                ...data.entries
                    .where((e) => !_isSystemField(e.key))
                    .map(
                      (e) => Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Row(
                          children: [
                            Text(
                              '${_prettyKey(e.key)}: ',
                              style: const TextStyle(
                                  color: Colors.white70,
                                  fontWeight: FontWeight.w600),
                            ),
                            Expanded(
                              child: Text(
                                e.value.toString(),
                                style: const TextStyle(color: Colors.white70),
                              ),
                            ),
                          ],
                        ),
                      ),
                    )
                    .toList(),
              ],
            ),
          );
        },
      ),
    );
  }

  // helper: remove underscores & capitalise
  String _prettyKey(String key) =>
      key.replaceAll('_', ' ').replaceFirstMapped(RegExp(r'^\w'),
          (m) => m.group(0)!.toUpperCase());

  bool _isSystemField(String k) => {
        'userId', 'user_id', 'frontDocumentUrl', 'backDocumentUrl',
        'selfieVideoUrl', 'submittedAt', 'timestamp', 'updatedAt',
        'kycstatus', 'step', 'documentTypeKey', 'livenessPassed',
        'selfieVideoReady',
      }.contains(k);
}

/* ────────────────────────── sub‑widgets ───────────────────────── */

class _NoKycWidget extends StatelessWidget {
  const _NoKycWidget();

  @override
  Widget build(BuildContext context) => Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.verified_user_outlined,
                size: 80, color: Colors.white54),
            SizedBox(height: 16),
            Text('no_kyc_submission'.tr(),
              style: TextStyle(color: Colors.white70),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      );
}

class _StatusChip extends StatelessWidget {
  final String status;
  const _StatusChip({required this.status});

  @override
  Widget build(BuildContext context) {
    Color bg;
    String label;
      switch (status.toLowerCase()) {
    case 'approved':
      bg = Colors.green;
      label = 'approved'.tr();
      break;
    case 'pending':
      bg = Colors.orange;
      label = 'pending'.tr();
      break;
    case 'rejected':
      bg = Colors.redAccent;
      label = 'rejected'.tr();
      break;
    default:
      bg = Colors.grey;
      label = 'not_submitted'.tr();
  }
    return Chip(
      backgroundColor: bg,
      label: Text(label,
          style: const TextStyle(
              fontWeight: FontWeight.bold, color: Colors.black)),
    );
  }
}

class _ImageCard extends StatelessWidget {
  final String? url;
  final String title;
  const _ImageCard({required this.title, required this.url});

  @override
  Widget build(BuildContext context) {
    return Card(
      color: const Color(0xFF131313),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      clipBehavior: Clip.hardEdge,
      child: Column(
        children: [
          Container(
            padding:
                const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            alignment: Alignment.centerLeft,
            child: Text(title,
                style: const TextStyle(
                    color: Colors.orange, fontWeight: FontWeight.bold)),
          ),
          url == null
              ? SizedBox(
                  height: 180,
                  child: Center(
                      child: Text('no_image'.tr(),
                          style: TextStyle(color: Colors.white54))))
              : GestureDetector(
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => _FullScreenImage(url: url!),
                    ),
                  ),
                  child: Hero(
                    tag: url!,
                    child: Image.network(
                      url!,
                      height: 180,
                      width: double.infinity,
                      fit: BoxFit.cover,
                      loadingBuilder:
                          (context, child, loadingProgress) =>
                              loadingProgress == null
                                  ? child
                                  : const SizedBox(
                                      height: 180,
                                      child: Center(
                                          child: CircularProgressIndicator(
                                              color: Colors.orange))),
                      errorBuilder: (c, e, s) => const SizedBox(
                          height: 180,
                          child: Center(
                              child: Icon(Icons.broken_image,
                                  color: Colors.redAccent))),
                    ),
                  ),
                ),
        ],
      ),
    );
  }
}

class _FullScreenImage extends StatelessWidget {
  final String url;
  const _FullScreenImage({required this.url});

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          iconTheme: const IconThemeData(color: Colors.white),
        ),
        body: Center(
          child: Hero(
            tag: url,
            child: InteractiveViewer(
              child: Image.network(url),
            ),
          ),
        ),
      );
}

class _VideoCard extends StatelessWidget {
  final String? url;
  const _VideoCard({this.url});

  @override
  Widget build(BuildContext context) {
    return Card(
      color: const Color(0xFF131313),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: ListTile(
        leading: const Icon(Icons.videocam, color: Colors.orange),
title: Text('selfie_video'.tr(),            style: TextStyle(color: Colors.white)),
subtitle: Text(url ?? 'no_video'.tr(),
            style: const TextStyle(color: Colors.white70)),
        trailing: url == null
            ? null
            : IconButton(
                icon: const Icon(Icons.open_in_new, color: Colors.orange),
                onPressed: () async {
                  if (await canLaunchUrl(Uri.parse(url!))) {
                    await launchUrl(Uri.parse(url!),
                        mode: LaunchMode.externalApplication);
                  }
                },
              ),
      ),
    );
  }
}
