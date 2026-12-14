// Previews the travel statement PDF, saves it to Downloads, or shares it.

import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:printing/printing.dart';

import '../models.dart';
import '../services/statement_files.dart';
import '../services/statement_pdf.dart';
import '../services/trip_history.dart';

const _backdrop = Color(0xFFE9EDEA);

class StatementScreen extends StatefulWidget {
  final CardReading card;
  final List<HistoryEntry> entries;
  const StatementScreen({super.key, required this.card, required this.entries});

  @override
  State<StatementScreen> createState() => _StatementScreenState();
}

class _StatementScreenState extends State<StatementScreen> {
  late final Future<Uint8List> _pdf = buildStatementPdf(card: widget.card, entries: widget.entries);
  late final String _name = statementFileName(DateTime.now());
  bool _saving = false;

  Future<void> _download() async {
    setState(() => _saving = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final uri = await StatementFiles.saveToDownloads(_name, await _pdf);
      messenger.showSnackBar(SnackBar(
        content: Text('Saved to Downloads as "$_name"'),
        action: SnackBarAction(
          label: 'Open',
          onPressed: () async {
            if (!await StatementFiles.openPdf(uri)) {
              messenger.showSnackBar(const SnackBar(content: Text('No app on this phone can open PDFs.')));
            }
          },
        ),
      ));
    } on StatementSaveException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _share() async => Printing.sharePdf(bytes: await _pdf, filename: _name);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _backdrop,
      appBar: AppBar(title: const Text('Travel statement'), backgroundColor: const Color(0xFFF4F6F3)),
      body: PdfPreview(
        build: (_) => _pdf,
        useActions: false,
        canChangePageFormat: false,
        canChangeOrientation: false,
        canDebug: false,
        pdfFileName: _name,
        scrollViewDecoration: const BoxDecoration(color: _backdrop),
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
          child: Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed: _saving ? null : _download,
                  icon: const Icon(Icons.download),
                  label: const Text('Download PDF'),
                  style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _share,
                  icon: const Icon(Icons.share_outlined),
                  label: const Text('Share'),
                  style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(50)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
