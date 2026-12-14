import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../chat/attachments.dart';

enum AttachSource { photos, camera, files }

typedef AttachmentPickerFn = Future<List<ChosenFile>> Function(AttachSource);

/// Phone photos are large; scale them down before they are uploaded.
const _maxPhotoSide = 2048.0;
const _photoQuality = 85;

/// Opens the phone's own pickers. Returns nothing if the person cancels.
Future<List<ChosenFile>> pickAttachments(AttachSource source) async {
  switch (source) {
    case AttachSource.photos:
      final shots = await ImagePicker().pickMultiImage(
        maxWidth: _maxPhotoSide,
        maxHeight: _maxPhotoSide,
        imageQuality: _photoQuality,
      );
      return [
        for (final x in shots)
          ChosenFile(path: x.path, name: x.name, mimeType: x.mimeType),
      ];
    case AttachSource.camera:
      final shot = await ImagePicker().pickImage(
        source: ImageSource.camera,
        maxWidth: _maxPhotoSide,
        maxHeight: _maxPhotoSide,
        imageQuality: _photoQuality,
      );
      return shot == null
          ? const []
          : [
              ChosenFile(
                path: shot.path,
                name: shot.name,
                mimeType: shot.mimeType,
              ),
            ];
    case AttachSource.files:
      final files = await FilePicker.pickFiles();
      return [
        for (final f in files)
          if (f.path != null) ChosenFile(path: f.path!, name: f.name),
      ];
  }
}

/// Bottom sheet that asks where to attach from.
Future<AttachSource?> chooseAttachSource(BuildContext context) =>
    showModalBottomSheet<AttachSource>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.photo_library_outlined),
              title: const Text('Photos'),
              onTap: () => Navigator.of(ctx).pop(AttachSource.photos),
            ),
            ListTile(
              leading: const Icon(Icons.photo_camera_outlined),
              title: const Text('Take a photo'),
              onTap: () => Navigator.of(ctx).pop(AttachSource.camera),
            ),
            ListTile(
              leading: const Icon(Icons.insert_drive_file_outlined),
              title: const Text('Files'),
              onTap: () => Navigator.of(ctx).pop(AttachSource.files),
            ),
          ],
        ),
      ),
    );

/// A short message for a picker failure (camera denied, etc.).
String pickerErrorMessage(Object e) => e is PlatformException
    ? (e.message ?? 'Could not open the picker.')
    : 'Could not open the picker.';
