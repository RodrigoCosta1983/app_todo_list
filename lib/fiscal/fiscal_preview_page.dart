import 'dart:io';

import 'package:flutter/material.dart';

import 'fiscal_camera_page.dart';
import 'fiscal_inputs.dart';
import 'nfce_rj.dart';

/// F2 demonstrator only. No list, history, AI or fiscal authentication writes.
class FiscalPreviewPage extends StatefulWidget {
  const FiscalPreviewPage({super.key, this.selectPdf, this.scanQr, this.openQr});

  final Future<FiscalReceiptCandidate?> Function()? selectPdf;
  final Future<NfceQrRj?> Function(BuildContext)? scanQr;
  final Future<bool> Function(NfceQrRj)? openQr;

  @override
  State<FiscalPreviewPage> createState() => _FiscalPreviewPageState();
}

class _FiscalPreviewPageState extends State<FiscalPreviewPage> {
  final _import = FiscalPdfImport();
  final _consult = OfficialFiscalConsultation();
  FiscalReceiptCandidate? _receipt;
  NfceQrRj? _qr;
  bool _busy = false;
  String? _message;

  bool get _nativeSupported => Platform.isAndroid || Platform.isIOS;

  Future<void> _execute(Future<void> Function() action, String error) async {
    if (_busy) return;
    setState(() { _busy = true; _message = null; });
    try {
      await action();
    } catch (_) {
      // Do not disclose file paths, raw fiscal text or the access key.
      if (mounted) setState(() => _message = error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _selectPdf() => _execute(() async {
    final result = await (widget.selectPdf ?? _import.select)();
    if (!mounted || result == null) return;
    setState(() => _receipt = result);
  }, 'Não foi possível ler este PDF. Confira se o documento tem texto e layout fiscal RJ compatível.');

  Future<void> _scanQr() => _execute(() async {
    final result = await (widget.scanQr ?? _nativeScan)(context);
    if (!mounted || result == null) return;
    final validated = NfceQrRj.parse(result.url.toString());
    if (validated.environment != 1) throw const FormatException('AMBIENTE_INVALIDO');
    setState(() => _qr = validated);
  }, 'Não foi possível capturar o QR Code fiscal.');

  static Future<NfceQrRj?> _nativeScan(BuildContext context) =>
      Navigator.of(context).push<NfceQrRj>(MaterialPageRoute<NfceQrRj>(
        builder: (_) => const FiscalCameraPage(),
      ));

  Future<void> _openQr() => _execute(() async {
    final qr = _qr;
    if (qr == null) return;
    final opened = await (widget.openQr ?? _consult.open)(qr);
    if (!mounted) return;
    setState(() => _message = opened
        ? 'Consulta aberta no navegador. A autenticidade ainda não foi verificada pelo app.'
        : 'Não foi possível abrir a consulta oficial.');
  }, 'Não foi possível abrir a consulta oficial.');

  static String _money(BigInt cents) {
    final negative = cents.isNegative;
    final absolute = cents.abs();
    final integer = (absolute ~/ BigInt.from(100)).toString();
    final decimal = (absolute % BigInt.from(100)).toString().padLeft(2, '0');
    return '${negative ? '-' : ''}R\$ $integer,$decimal';
  }

  static String _issue(String code) => switch (code) {
    'CONTAGEM_DIVERGENTE' => 'Quantidade de itens divergente',
    'SOMA_ITENS_DIVERGENTE' => 'Soma dos produtos divergente',
    'DESCONTO_NAO_INFORMADO' => 'Desconto não informado',
    'TOTAL_PAGAR_DIVERGENTE' => 'Valor a pagar divergente',
    _ => 'Inconsistência fiscal não reconhecida',
  };

  @override
  Widget build(BuildContext context) {
    final receipt = _receipt;
    final qr = _qr;
    return PopScope(
      canPop: !_busy,
      child: Scaffold(
        appBar: AppBar(title: const Text('Leitura fiscal')),
        body: ListView(padding: const EdgeInsets.all(16), children: [
          const Text('Prévia fiscal — NFC-e do RJ. Nenhuma alteração será feita nas listas.'),
          const SizedBox(height: 12),
          ElevatedButton.icon(
            key: const ValueKey('fiscal_scan'),
            onPressed: !_busy && (_nativeSupported || widget.scanQr != null) ? _scanQr : null,
            icon: const Icon(Icons.qr_code_scanner), label: const Text('Escanear QR Code'),
          ),
          if (qr != null) ...[
            const Text('QR Code estruturalmente válido. A autenticidade depende da consulta oficial.'),
            const Text('consultadfe.fazenda.rj.gov.br'),
            ElevatedButton(
              key: const ValueKey('fiscal_consult'),
              onPressed: _busy ? null : _openQr,
              child: const Text('Abrir consulta oficial'),
            ),
            const Text('Se disponível, salve o PDF da consulta e importe-o manualmente.'),
          ],
          const SizedBox(height: 12),
          ElevatedButton.icon(
            key: const ValueKey('fiscal_pdf'),
            onPressed: !_busy && (_nativeSupported || widget.selectPdf != null) ? _selectPdf : null,
            icon: const Icon(Icons.picture_as_pdf), label: const Text('Importar PDF'),
          ),
          if (!_nativeSupported && widget.selectPdf == null && widget.scanQr == null)
            const Text('Captura e extração nativa disponíveis em Android/iOS; ainda aguardam homologação.'),
          if (_busy) const Padding(padding: EdgeInsets.all(8), child: LinearProgressIndicator()),
          if (_message != null) Text(_message!, key: const ValueKey('fiscal_message')),
          if (receipt != null) ...[
            const Divider(),
            const Text('Prévia do PDF — autenticidade não verificada'),
            if (qr != null) const Text('O PDF não foi vinculado nem autenticado pelo QR Code.'),
            Text('Itens extraídos: ${receipt.items.length} / ${receipt.declaredCount}'),
            Text('Soma dos itens: ${_money(receipt.sumItemCents)}'),
            Text('Total declarado: ${_money(receipt.grossCents)}'),
            Text('Desconto: ${receipt.discountCents == null ? 'Não informado' : _money(receipt.discountCents!)}'),
            Text('Valor a pagar: ${_money(receipt.payableCents)}'),
            Text(receipt.structurallyConsistent ? 'Conferência estrutural sem divergências' : 'Revisão necessária — divergências fiscais'),
            for (final issue in receipt.issues) Text(_issue(issue)),
            for (final item in receipt.items)
              ListTile(title: Text(item.description),
                subtitle: Text('${item.quantity} ${item.unit} × R\$ ${item.unitPrice}'),
                trailing: Text(_money(item.totalCents))),
          ],
        ]),
      ),
    );
  }
}
