import 'dart:io';

import 'package:tars_json_codegen/src/cli/runner.dart';

Future<void> main(List<String> args) async {
  exitCode = await runCli(args);
}
