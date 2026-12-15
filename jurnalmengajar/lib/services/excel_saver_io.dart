import 'dart:typed_data';
import 'package:share_plus/share_plus.dart';

Future<void> saveOrDownloadExcelFile(List<int> bytes, String fileName) async {
  final uint8Bytes = bytes is Uint8List ? bytes : Uint8List.fromList(bytes);
  await SharePlus.instance.share(
    ShareParams(
      files: [
        XFile.fromData(
          uint8Bytes,
          mimeType: 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
        ),
      ],
      fileNameOverrides: [fileName],
    ),
  );
}
