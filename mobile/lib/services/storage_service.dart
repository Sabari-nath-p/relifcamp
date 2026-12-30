import 'dart:io';

import 'package:firebase_storage/firebase_storage.dart';
import 'package:image_picker/image_picker.dart';

class StorageService {
  Future<String?> pickAndUpload(String folder, {ImageSource source = ImageSource.camera}) async {
    final picked = await ImagePicker().pickImage(source: source, maxWidth: 1600, imageQuality: 70);
    if (picked == null) return null;
    final reference = FirebaseStorage.instance.ref('$folder/${DateTime.now().millisecondsSinceEpoch}.jpg');
    await reference.putFile(File(picked.path), SettableMetadata(contentType: 'image/jpeg')).timeout(const Duration(seconds: 45));
    return reference.getDownloadURL();
  }
}

final storageService = StorageService();
