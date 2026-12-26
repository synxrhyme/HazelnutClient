import 'package:code_assets/code_assets.dart';
import 'package:hooks/hooks.dart';
import 'package:logging/logging.dart';
import 'package:native_toolchain_c/native_toolchain_c.dart';

// Kopie von mlkem_native 1.0.4 (pub.dev), auf die gebauten Dateien gekürzt. Einzige Änderung: Windows-Weichen
// in dieser Datei, denn das Original übergibt GCC-Flags und eine GNU-Assemblerdatei an MSVC.
void main(List<String> args) async {
  await build(args, (input, output) async {
    final targetOS = input.config.code.targetOS;
    final arch = input.config.code.targetArchitecture;
    final windows = targetOS == OS.windows;

    final levels = [512, 768, 1024];

    for (final level in levels) {
      final cBuilder = CBuilder.library(
        name: 'mlkem${level}_native',
        assetName: 'src/mlkem${level}_bindings.dart',
        sources: [
          'src/mlkem-native/mlkem/mlkem_native.c',
          if (!windows) 'src/mlkem-native/mlkem/mlkem_native_asm.S',
          'src/os_rng.c',
        ],
        // Include directories (equivalent to target_include_directories)
        includes: [
          'src/include',
          'src', // For multilevel_config.h and potentially other local includes
          'src/mlkem-native/mlkem', // MLK_INCLUDE_DIR from your CMake
          'src/mlkem-native/mlkem/src',
          'src/mlkem-native', // ${CMAKE_CURRENT_LIST_DIR}/mlkem-native
        ],

        libraries: [if (windows) 'bcrypt'],
        flags: windows ? [] : [
          '-Wall',
          '-Wextra',
          '-Werror',
          '-Wmissing-prototypes',
          '-Wshadow',
          '-Wpointer-arith',
          '-Wno-long-long',
          '-Wno-unknown-pragmas',
          '-Wredundant-decls',
          '-Wno-unused-command-line-argument',
          '-Wno-unused-function',
          '-fomit-frame-pointer',
          '-std=c99',
          '-pedantic',
          if (targetOS == OS.macOS || targetOS == OS.iOS) ...[
            '-framework',
            'Security',
            '-framework',
            'Foundation',
          ],
          if (targetOS == OS.macOS && arch == Architecture.arm64)
            '-DMLK_FORCE_AARCH64',
          if (targetOS == OS.android) '-Wl,-z,max-page-size=16384',
        ],
        // Compiler defines (equivalent to target_compile_definitions)
        defines: {
          'MLK_CONFIG_PARAMETER_SET': '$level',
          'MLK_CONFIG_NAMESPACE_PREFIX': 'mlkem$level',
          // Define DART_SHARED_LIB to ensure proper symbol visibility if needed
          'DART_SHARED_LIB': null,
          if (windows) 'MLK_CONFIG_EXTERNAL_API_QUALIFIER': '__declspec(dllexport)',
        },
      );
      await cBuilder.run(
        input: input,
        output: output,
        logger: Logger('')
          ..level = .ALL
          ..onRecord.listen((record) => print(record.message)),
      );
    }
  });
}
