import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';

void main() {
  final entry = File('bin/throwback.dart').absolute.path;
  final skill = File('skills/throwback/SKILL.md').readAsBytesSync();
  late Directory project;
  late Directory home;
  late File local;
  late File global;

  File destination(Directory base) =>
      File(p.join(base.path, '.agents', 'skills', 'throwback', 'SKILL.md'));

  setUp(() {
    final root = Directory.systemTemp.createTempSync('throwback install ');
    addTearDown(() => root.deleteSync(recursive: true));
    project = Directory(p.join(root.path, 'my project'))..createSync();
    home = Directory(p.join(root.path, 'my home'))..createSync();
    local = destination(project);
    global = destination(home);
  });

  Future<String> install(
    List<String> args, {
    bool succeeds = true,
    bool json = false,
  }) async {
    final result = await Process.run(
      Platform.resolvedExecutable,
      [entry, if (json) '--json', 'install-skill', ...args],
      workingDirectory: project.path,
      environment: {'HOME': home.path, 'USERPROFILE': home.path},
    );
    expect(
      result.exitCode,
      succeeds ? isZero : isNonZero,
      reason: '${result.stderr}\n${result.stdout}',
    );
    return result.stdout as String;
  }

  test('installs the exact skill locally and can be repeated', () async {
    await install([]);
    expect(local.readAsBytesSync(), skill);
    await install([]);
    expect(local.readAsBytesSync(), skill);
    expect(global.existsSync(), isFalse);
  });

  test(
    '--json before the command never executes the project entry point',
    () async {
      final sentinel = File(p.join(project.path, 'tool', 'throwback.dart'));
      sentinel.parent.createSync();
      sentinel.writeAsStringSync("""
import 'dart:io';
void main() {
  File('launched').createSync();
  exit(91);
}
""");

      for (final status in ['installed', 'unchanged']) {
        final output = await install([], json: true);
        final report = jsonDecode(output) as Map<String, Object?>;
        expect(report['status'], status);
        expect(report['exitCode'], 0);
        expect(
          FileSystemEntity.identicalSync(report['path']! as String, local.path),
          isTrue,
        );
        expect(File(p.join(project.path, 'launched')).existsSync(), isFalse);
      }
    },
  );

  test('--global installs only under the user home', () async {
    await install(['--global']);
    expect(global.readAsBytesSync(), skill);
    expect(project.listSync(), isEmpty);
  });

  test(
    'preserves edits unless forced and leaves sibling files alone',
    () async {
      local.parent.createSync(recursive: true);
      local.writeAsStringSync('edited');
      final notes = File(p.join(local.parent.path, 'notes'))
        ..writeAsStringSync('keep');
      await install([], succeeds: false);
      expect(local.readAsStringSync(), 'edited');
      await install(['--force']);
      expect(local.readAsBytesSync(), skill);
      expect(notes.readAsStringSync(), 'keep');
    },
  );

  test('a damaged skill needs --force and is replaced byte for byte', () async {
    local.parent.createSync(recursive: true);
    final damaged = [...skill]..[0] = 0xff;
    local.writeAsBytesSync(damaged);
    await install([], succeeds: false);
    expect(local.readAsBytesSync(), damaged);
    await install(['--force']);
    expect(local.readAsBytesSync(), skill);
  });

  test('a misplaced help flag never launches a scenario runner', () async {
    final runner = File(p.join(project.path, 'tool', 'throwback.dart'));
    runner.parent.createSync();
    runner.writeAsStringSync('void main() => print("ran project");');
    final result = await Process.run(Platform.resolvedExecutable, [
      entry,
      'explore',
      'test',
      '--max-cases',
      '--help',
    ], workingDirectory: project.path);
    expect(result.exitCode, 64);
    expect(result.stdout, isNot(contains('ran project')));
  });

  test('--force refuses a directory in place of SKILL.md', () async {
    Directory(local.path).createSync(recursive: true);
    await install(['--force'], succeeds: false);
    expect(Directory(local.path).existsSync(), isTrue);
  });

  group(
    'linked paths',
    () {
      test('--force refuses a linked parent directory', () async {
        Link(p.join(project.path, '.agents')).createSync(home.path);
        await install(['--force'], succeeds: false);
        expect(home.listSync(), isEmpty);
      });

      test('--force refuses a linked destination', () async {
        local.parent.createSync(recursive: true);
        final target = File(p.join(home.path, 'notes'))
          ..writeAsStringSync('keep');
        Link(local.path).createSync(target.path);
        await install(['--force'], succeeds: false);
        expect(Link(local.path).existsSync(), isTrue);
        expect(target.readAsStringSync(), 'keep');
      });
    },
    skip: Platform.isWindows
        ? 'Creating symlinks may require privileges'
        : false,
  );

  test('help describes both options without installing', () async {
    final help = await install(['--help']);
    expect(help, contains('--global'));
    expect(help, contains('--force'));
    expect(project.listSync(), isEmpty);
    expect(global.existsSync(), isFalse);
  });

  test('rejects unknown options before installing', () async {
    await install(['--unknown'], succeeds: false);
    expect(project.listSync(), isEmpty);
    expect(global.existsSync(), isFalse);
  });
}
