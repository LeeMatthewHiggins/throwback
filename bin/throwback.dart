import 'dart:io';

import 'package:throwback/cli.dart';

Future<void> main(List<String> args) async {
  exitCode = await runProject(args);
}
