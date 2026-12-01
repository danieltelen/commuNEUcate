import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../utils/toast.dart';

class AdminScanScreen extends StatefulWidget {
  const AdminScanScreen({super.key});

  @override
  State<AdminScanScreen> createState() => _AdminScanScreenState();
}

class _AdminScanScreenState extends State<AdminScanScreen> {
  final MobileScannerController controller = MobileScannerController(
    formats: const [BarcodeFormat.qrCode],
  );
  bool _isProcessing = false;
  bool _hasPermission = false;

  @override
  void initState() {
    super.initState();
    _checkPermission();
  }

  Future<void> _checkPermission() async {
    final status = await Permission.camera.request();
    if (mounted) {
      setState(() {
        _hasPermission = status.isGranted;
      });
      if (status.isGranted) await controller.start();
    }
  }

  void _onDetect(BarcodeCapture capture) async {
    if (_isProcessing) return;
    final List<Barcode> barcodes = capture.barcodes;
    if (barcodes.isNotEmpty) {
      final String code = barcodes.first.rawValue ?? '';
      if (code.isNotEmpty) {
        setState(() => _isProcessing = true);
        controller.stop();
        
        try {
          final normalized = code.startsWith('CLAIM:') ? code.substring(6) : code;
          final parsedId = int.tryParse(normalized);
          
          if (parsedId != null) {
            final claim = await Supabase.instance.client.from('claims').select('*, reports(*)')
                .eq('report_id', parsedId).eq('status', 'pending').maybeSingle();
            if (claim == null) {
              _showError('No pending claim found for this item.');
            } else if (mounted) {
              await _showClaim(claim);
            }
          } else {
            final res = await Supabase.instance.client.from('profiles').select('*').eq('id', code).maybeSingle();
            if (res != null) {
              if (mounted) {
                showTopToast(context, 'Scanned User: ${res['full_name'] ?? res['email']}');
                Future.delayed(const Duration(seconds: 2), () {
                  if (mounted) {
                    setState(() => _isProcessing = false);
                    controller.start();
                  }
                });
              }
            } else {
              _showError('Invalid QR Code.');
            }
          }
        } catch (e) {
          _showError('Error reading QR Code.');
        }
      }
    }
  }

  Future<void> _showClaim(Map<String, dynamic> claim) async {
    final report = Map<String, dynamic>.from(claim['reports'] as Map? ?? {});
    final userId = claim['claimer_id']?.toString() ?? '';
    final profile = userId.isEmpty ? null : await Supabase.instance.client
        .from('profiles').select('full_name,email').eq('id', userId).maybeSingle();
    String? proofUrl;
    final proofPath = claim['proof_image_url']?.toString();
    if (proofPath != null && proofPath.isNotEmpty) {
      try {
        proofUrl = await Supabase.instance.client.storage.from('claim_proofs').createSignedUrl(proofPath, 900);
      } catch (_) {}
    }
    if (!mounted) return;
    await showDialog<void>(context: context, builder: (dialogContext) => AlertDialog(
      backgroundColor: const Color(0xFF111120),
      title: Text('Claim validation - ${report['item_name'] ?? 'Item'}', style: const TextStyle(color: Colors.white)),
      content: SingleChildScrollView(child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
        Text('Claimant: ${profile?['full_name'] ?? profile?['email'] ?? userId}', style: const TextStyle(color: Colors.white70)),
        const SizedBox(height: 10),
        Text('Security answer: ${claim['security_answer'] ?? '-'}', style: const TextStyle(color: Colors.white70)),
        if (proofUrl != null) ...[
          const SizedBox(height: 14),
          ClipRRect(borderRadius: BorderRadius.circular(10), child: Image.network(proofUrl, height: 220, fit: BoxFit.contain,
            errorBuilder: (_, __, ___) => const Text('Could not load proof image', style: TextStyle(color: Colors.white70)))),
        ],
      ])),
      actions: [TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Close'))],
    ));
    if (mounted) {
      setState(() => _isProcessing = false);
      await controller.start();
    }
  }

  void _showError(String msg) {
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg), backgroundColor: Colors.red));
      Future.delayed(const Duration(seconds: 2), () {
        if (mounted) {
          setState(() => _isProcessing = false);
          controller.start();
        }
      });
    }
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_hasPermission) {
      return Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(title: const Text('Scan to Claim')),
        body: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(Icons.camera_alt_outlined, size: 64, color: Colors.grey),
              const SizedBox(height: 16),
              const Text('Camera permission is required', style: TextStyle(color: Colors.white)),
              const SizedBox(height: 16),
              ElevatedButton(
                onPressed: () async {
                  if (await Permission.camera.isPermanentlyDenied) {
                    await openAppSettings();
                  } else {
                    await _checkPermission();
                  }
                },
                child: const Text('Enable Camera'),
              ),
            ],
          ),
        ),
      );
    }

    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(title: const Text('Scan to Claim'), automaticallyImplyLeading: false),
      body: Stack(
        children: [
          MobileScanner(
            controller: controller,
            onDetect: _onDetect,
          ),
          if (_isProcessing)
            const Center(
              child: CircularProgressIndicator(color: Color(0xFF0FE0B0)),
            ),
          Center(
            child: Container(
              width: 250,
              height: 250,
              decoration: BoxDecoration(
                border: Border.all(color: const Color(0xFF0FE0B0), width: 3),
                borderRadius: BorderRadius.circular(16),
              ),
            ),
          ),
          Positioned(
            bottom: 40,
            left: 0,
            right: 0,
            child: Center(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
                decoration: BoxDecoration(
                  color: Colors.black54,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: const Text('Point camera at QR Code', style: TextStyle(color: Colors.white)),
              ),
            ),
          )
        ],
      ),
    );
  }
}
