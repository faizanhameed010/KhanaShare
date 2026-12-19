import 'dart:typed_data';

import 'package:image_picker/image_picker.dart';

Future<({Uint8List bytes, String mimeType})?> pickEvidenceImage() async {
  final file = await ImagePicker().pickImage(
    source: ImageSource.gallery,
    maxWidth: 1600,
    requestFullMetadata: false,
  );
  if (file == null) return null;
  if (await file.length() > 5 * 1024 * 1024) {
    throw const FormatException('Choose an image under 5 MB.');
  }
  final bytes = await file.readAsBytes();
  final mime = switch (bytes) {
    [0xff, 0xd8, 0xff, ...] => 'image/jpeg',
    [137, 80, 78, 71, 13, 10, 26, 10, ...] => 'image/png',
    [82, 73, 70, 70, _, _, _, _, 87, 69, 66, 80, ...] => 'image/webp',
    _ => throw const FormatException('Choose a JPEG, PNG or WebP image.'),
  };
  return (bytes: bytes, mimeType: mime);
}
