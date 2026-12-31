import 'dart:io';

import 'package:throwback/cli.dart';

import '../examples/stale_search.dart';

Future<void> main(List<String> args) async {
  exitCode = await runThrowback(args, [searchScenario(guard: true)]);
}
