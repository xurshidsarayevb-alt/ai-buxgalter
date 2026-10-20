import 'package:flutter/services.dart';

import 'nas.dart';
import 'nas_backup.dart';

Object nasFileError(Object error) => error is MissingPluginException
    ? const FormatException('NAS_FILE_PLATFORM')
    : error is PlatformException
    ? FormatException(
        error.code == 'FILE_SIZE' ? 'NAS_EXPORT_SIZE' : 'NAS_BACKUP_IO',
      )
    : error is FormatException && error.message.toString().startsWith('NAS_')
    ? error
    : const FormatException('NAS_BACKUP_IO');

class NasFiles {
  const NasFiles();
  static const channel = MethodChannel('uz.aibuxgalter/files');
  Future<bool> save(String name, String mime, Uint8List bytes) async {
    if (bytes.length > NasBackupCodec.maximumBytes) nasFail('NAS_EXPORT_SIZE');
    return await channel.invokeMethod<bool>('saveBytes', {
          'name': name,
          'mime': mime,
          'bytes': bytes,
        }) ==
        true;
  }

  Future<Uint8List?> open() async {
    final bytes = await channel.invokeMethod<Uint8List>('openBytes');
    if (bytes != null && bytes.length > NasBackupCodec.maximumBytes) {
      nasFail('NAS_EXPORT_SIZE');
    }
    return bytes;
  }

  Future<String?> chooseFolder() =>
      channel.invokeMethod<String>('chooseBackupFolder');
  Future<void> writeFolder(String uri, String name, Uint8List bytes) async {
    if (bytes.length > NasBackupCodec.maximumBytes) nasFail('NAS_EXPORT_SIZE');
    if (await channel.invokeMethod<bool>('writeBackup', {
          'folder': uri,
          'name': name,
          'bytes': bytes,
        }) !=
        true) {
      nasFail('NAS_BACKUP_IO');
    }
  }
}
