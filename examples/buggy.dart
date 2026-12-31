import 'dart:io';

import 'package:throwback/cli.dart';

import 'stale_search.dart';

Future<void> main(List<String> args) async {
  exitCode = await runThrowback(args, [searchScenario(guard: false)]);
}
