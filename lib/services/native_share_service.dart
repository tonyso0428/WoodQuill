import 'package:flutter/services.dart';

class NativeShareService {
  static const MethodChannel _channel = MethodChannel('com.woodquill/native_share');

  static Future<void> shareFile({
    required String path,
    required String subject,
    String mimeType = '*/*',
  }) async {
    await _channel.invokeMethod<bool>('shareFile', {
      'path': path,
      'subject': subject,
      'mimeType': mimeType,
    });
  }
}
