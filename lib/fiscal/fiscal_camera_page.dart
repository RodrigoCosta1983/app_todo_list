import 'dart:async';
import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'fiscal_inputs.dart';
import 'nfce_rj.dart';

/// Candidate route for Android. No browsing or persistence during scanning.
/// Physical camera, permission and lifecycle still require device validation.
class FiscalCameraPage extends StatefulWidget {
  const FiscalCameraPage({super.key});
  @override
  State<FiscalCameraPage> createState() => _FiscalCameraPageState();
}

class _FiscalCameraPageState extends State<FiscalCameraPage> {
  final _gate = FiscalQrGate();
  final _controller = MobileScannerController(
    formats: [BarcodeFormat.qrCode], returnImage: false,
  );
  void _onDetect(BarcodeCapture capture) {
    if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
    final NfceQrRj? qr = _gate.accept(capture.barcodes
      .where((b) => b.format == BarcodeFormat.qrCode).map((b) => b.rawValue));
    if (qr != null) Navigator.of(context).pop(qr);
  }
  @override
  void dispose() {
    unawaited(_controller.dispose());
    super.dispose();
  }
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Ler QR Code fiscal')),
    body: Column(children: [
      const Padding(padding: EdgeInsets.all(12), child: Text(
        'Aponte para o QR Code da NFC-e do RJ. A consulta não será aberta automaticamente.')),
      Expanded(child: MobileScanner(controller: _controller, onDetect: _onDetect)),
    ]),
  );
}
