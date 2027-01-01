import 'dart:io';
import 'dart:isolate';

import 'package:args/command_runner.dart';
import 'package:path/path.dart' as p;

import '../files.dart';
import 'throwback_command.dart';

/// Install the skill that belongs to this CLI, independent of any project.
final class InstallSkillCommand extends Command<Report> {
  InstallSkillCommand() {
    argParser
      ..addFlag(
        'global',
        negatable: false,
        help: 'Install under your home directory for all projects.',
      )
      ..addFlag(
        'force',
        negatable: false,
        help: 'Replace a different SKILL.md after reviewing your edits.',
      );
  }

  @override
  String get name => 'install-skill';

  @override
  String get description =>
      'Install the bundled agent skill in .agents/skills/throwback/.';

  @override
  bool get takesArguments => false;

  @override
  Future<Report> run() async {
    for (final option in ['timeout-ms', 'runner']) {
      if (globalResults!.wasParsed(option)) {
        usageException('--$option only applies to scenario commands.');
      }
    }
    // A globally activated script runs from a snapshot outside its package.
    final library = await Isolate.resolvePackageUri(
      Uri.parse('package:throwback/throwback.dart'),
    );
    if (library == null || library.scheme != 'file') {
      return {
        'status': 'inconclusive',
        'message':
            'Cannot locate Throwback. Run dart pub global activate throwback.',
      };
    }
    final source = File.fromUri(
      library.resolve('../skills/throwback/SKILL.md'),
    );
    final contents = source.readAsBytesSync();
    final root = argResults!.flag('global') ? _home() : Directory.current.path;
    final target = skillDestination(root);
    final changed = _install(
      target,
      contents,
      force: argResults!.flag('force'),
    );
    return {
      'status': changed ? 'installed' : 'unchanged',
      'path': target.path,
      'message': changed
          ? r'Installed $throwback'
          : r'$throwback is up to date',
    };
  }
}

String _home() {
  final key = Platform.isWindows ? 'USERPROFILE' : 'HOME';
  final home = Platform.environment[key];
  if (home == null || !p.isAbsolute(home) || !Directory(home).existsSync()) {
    throw FormatException('Set $key to your home directory');
  }
  return home;
}

bool _matches(File file, List<int> contents) {
  if (file.lengthSync() != contents.length) return false;
  final bytes = file.readAsBytesSync();
  if (bytes.length != contents.length) return false;
  for (var i = 0; i < bytes.length; i++) {
    if (bytes[i] != contents[i]) return false;
  }
  return true;
}

bool _install(File target, List<int> contents, {required bool force}) {
  final type = FileSystemEntity.typeSync(target.path, followLinks: false);
  if (type == FileSystemEntityType.notFound) {
    target.createSync(exclusive: true);
    try {
      target.writeAsBytesSync(contents, flush: true);
    } on FileSystemException {
      target.deleteSync();
      rethrow;
    }
    return true;
  }
  if (type != FileSystemEntityType.file) {
    throw const FormatException('Expected a regular SKILL.md without symlinks');
  }
  if (_matches(target, contents)) return false;
  if (!force) {
    throw const FormatException(
      'SKILL.md differs. Review your edits before using --force.',
    );
  }
  // Replace only the skill file, leaving other files and hard links intact.
  final staging = target.parent.createTempSync('.install-');
  try {
    final staged = File(p.join(staging.path, 'SKILL.md'));
    staged.writeAsBytesSync(contents, flush: true);
    staged.renameSync(target.path);
  } finally {
    staging.deleteSync(recursive: true);
  }
  return true;
}
