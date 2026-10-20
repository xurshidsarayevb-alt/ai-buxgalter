import 'dart:async';
import 'dart:isolate';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/controller.dart';
import '../core/nas_export.dart';
import '../core/nas_files.dart';
import 'app.dart';

class NasExportMenu extends StatefulWidget {
  const NasExportMenu({
    required this.c,
    required this.document,
    required this.filePrefix,
    this.label = 'Yuklab olish',
    super.key,
  });
  final AppController c;
  final Future<NasExportDocument> Function() document;
  final String filePrefix, label;
  @override
  State<NasExportMenu> createState() => _NasExportMenuState();
}

class _NasExportMenuState extends State<NasExportMenu> {
  bool busy = false;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: busy
        ? const ListTile(
            leading: SizedBox(
              width: 22,
              height: 22,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
            title: Text('Fayl tayyorlanmoqda...'),
          )
        : PopupMenuButton<String>(
            onSelected: (format) => unawaited(save(format)),
            itemBuilder: (_) => [
              const PopupMenuItem(value: 'pdf', child: Text('PDF (.pdf)')),
              const PopupMenuItem(value: 'docx', child: Text('Word (.docx)')),
              const PopupMenuItem(value: 'xlsx', child: Text('Excel (.xlsx)')),
            ],
            child: InputDecorator(
              decoration: const InputDecoration(
                border: OutlineInputBorder(),
                prefixIcon: Icon(Icons.download_outlined),
              ),
              child: Text('${widget.label} · PDF / Word / Excel'),
            ),
          ),
  );

  Future<void> save(String format) async {
    setState(() => busy = true);
    try {
      final doc = await widget.document();
      const exporter = NasDocumentExporter();
      final regular = format == 'pdf'
          ? await rootBundle.load('assets/fonts/DejaVuSans.ttf')
          : null;
      final bold = format == 'pdf'
          ? await rootBundle.load('assets/fonts/DejaVuSans-Bold.ttf')
          : null;
      final bytes = await Isolate.run(
        () async => switch (format) {
          'pdf' => await exporter.pdf(doc, regular: regular!, bold: bold!),
          'docx' => exporter.docx(doc),
          'xlsx' => exporter.xlsx(doc),
          _ => throw const FormatException('NAS_EXPORT'),
        },
      );
      if (!mounted) return;
      final prefix = widget.filePrefix.replaceAll(
        RegExp(r'[^A-Za-z0-9_-]'),
        '_',
      );
      final day = DateTime.now().toIso8601String().substring(0, 10);
      final mime = switch (format) {
        'pdf' => 'application/pdf',
        'docx' => 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
        _ =>
          'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
      };
      final saved = await const NasFiles().save(
        '$prefix-$day.$format',
        mime,
        bytes,
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(saved ? 'Fayl saqlandi.' : 'Saqlash bekor qilindi.'),
          ),
        );
      }
    } catch (error) {
      if (mounted) showError(context, widget.c, nasFileError(error));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }
}
