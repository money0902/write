import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../constants/app_constants.dart';

class BackupFile {
  final String name;
  final String path;
  final DateTime modified;
  final int sizeBytes;

  BackupFile({
    required this.name,
    required this.path,
    required this.modified,
    required this.sizeBytes,
  });
}

/// 全库备份/恢复工具（§20 功能 10A）
class BackupUtils {
  BackupUtils._();

  /// 获取当前数据库文件路径
  static Future<String> _currentDbPath() async {
    final dir = await getApplicationSupportDirectory();
    return p.join(dir.path, AppConstants.dbFileName);
  }

  /// 获取备份目录（Documents/write备份）
  static Future<Directory> _backupDir() async {
    final docs = await getApplicationDocumentsDirectory();
    final dir = Directory(p.join(docs.path, 'write备份'));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  /// 立即备份数据库。返回备份文件路径。
  static Future<String> backupNow() async {
    final dbPath = await _currentDbPath();
    final dbFile = File(dbPath);
    final dir = await _backupDir();
    final dt = DateTime.now();
    final cleanName =
        'write_${dt.year}${dt.month.toString().padLeft(2, '0')}${dt.day.toString().padLeft(2, '0')}_${dt.hour.toString().padLeft(2, '0')}${dt.minute.toString().padLeft(2, '0')}${dt.second.toString().padLeft(2, '0')}.db';
    final backupFile = File(p.join(dir.path, cleanName));
    if (await dbFile.exists()) {
      await dbFile.copy(backupFile.path);
    } else {
      await backupFile.writeAsBytes(const []);
    }
    return backupFile.path;
  }

  /// 列出所有备份文件（按修改时间倒序）
  static Future<List<BackupFile>> listBackups() async {
    final dir = await _backupDir();
    if (!await dir.exists()) return const [];
    final files = await dir.list().toList();
    final list = <BackupFile>[];
    for (final f in files) {
      if (f is File && f.path.toLowerCase().endsWith('.db')) {
        final stat = await f.stat();
        list.add(BackupFile(
          name: p.basename(f.path),
          path: f.path,
          modified: stat.modified,
          sizeBytes: stat.size,
        ));
      }
    }
    list.sort((a, b) => b.modified.compareTo(a.modified));
    return list;
  }

  /// 恢复备份文件（覆盖当前数据库）
  /// 注意：恢复后需重启应用或重新加载数据，当前实现直接复制文件。
  static Future<void> restoreBackup(String backupPath) async {
    final src = File(backupPath);
    if (!await src.exists()) {
      throw Exception('备份文件不存在：$backupPath');
    }
    final dbPath = await _currentDbPath();
    final dst = File(dbPath);
    // 备份当前（可选但稳妥）——不强制，避免产生过多文件
    await src.copy(dst.path);
  }

  /// 删除备份文件
  static Future<void> deleteBackup(String backupPath) async {
    final f = File(backupPath);
    if (await f.exists()) await f.delete();
  }
}
