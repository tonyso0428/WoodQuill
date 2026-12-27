import 'dart:io';
import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:intl/intl.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import '../domain/export/docx_exporter.dart';
import '../domain/export/export_models.dart';
import '../domain/export/pdf_exporter.dart';
import '../domain/export/txt_exporter.dart';
import 'native_share_service.dart';

class ExportResult {
  const ExportResult({
    required this.tempFilePath,
    required this.suggestedFileName,
    required this.bytes,
  });

  final String tempFilePath;
  final String suggestedFileName;
  final Uint8List bytes;
}

class ExportOrchestrator {
  static Future<ExportResult> generate(BookExportPayload payload) async {
    final safeTitle = payload.book.title
        .replaceAll(RegExp(r'[\\/:*?"<>|]'), '_')
        .trim();
    final dateTag = DateFormat('yyyyMMdd_HHmm').format(DateTime.now());
    final ext = payload.options.format.extension;
    final fileName = '${safeTitle.isEmpty ? "WoodQuill" : safeTitle}_$dateTag.$ext';

    late Uint8List bytes;
    switch (payload.options.format) {
      case ExportFormat.docx:
        bytes = DocxOoxmlExporter.exportBytes(payload);
      case ExportFormat.pdf:
        bytes = await PdfBookExporter.exportBytes(payload);
      case ExportFormat.txt:
        bytes = TxtBookExporter.exportBytes(payload);
    }

    final tempDir = await getTemporaryDirectory();
    final exportDir = Directory(p.join(tempDir.path, 'woodquill_exports'));
    if (!await exportDir.exists()) {
      await exportDir.create(recursive: true);
    }
    final filePath = p.join(exportDir.path, fileName);
    await File(filePath).writeAsBytes(bytes, flush: true);

    return ExportResult(
      tempFilePath: filePath,
      suggestedFileName: fileName,
      bytes: bytes,
    );
  }

  /// Opens the native Android Share Sheet (WeChat, Mail, Files, WPS, Drive, etc.).
  static Future<void> shareExportedFile(ExportResult result) async {
    final lower = result.suggestedFileName.toLowerCase();
    final mime = lower.endsWith('.pdf')
        ? 'application/pdf'
        : (lower.endsWith('.docx')
            ? 'application/vnd.openxmlformats-officedocument.wordprocessingml.document'
            : 'text/plain');
    await NativeShareService.shareFile(
      path: result.tempFilePath,
      subject: result.suggestedFileName,
      mimeType: mime,
    );
  }

  /// Saves directly to a user-chosen Android folder via SAF / FilePicker.
  /// Returns saved URI string (or null if user canceled).
  static Future<String?> saveToDevice(ExportResult result) async {
    final saved = await FilePicker.saveFile(
      dialogTitle: '保存导出文件',
      fileName: result.suggestedFileName,
      bytes: result.bytes,
    );
    return saved?.toString();
  }
}
