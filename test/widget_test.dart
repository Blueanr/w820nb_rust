import 'dart:io';

import 'package:edifier_core_ffi/edifier_core_ffi.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:w820nb_poweroff/main.dart';
import 'package:w820nb_poweroff/services/app_controller.dart';

String _findTestRustLibrary() {
  final candidates = [
    'packages/edifier_core_ffi/rust/target/release/edifier_core_ffi.dll',
    'packages/edifier_core_ffi/rust/target/debug/edifier_core_ffi.dll',
    'packages/edifier_core_ffi/rust/target/release/libedifier_core_ffi.so',
    'packages/edifier_core_ffi/rust/target/debug/libedifier_core_ffi.so',
    'packages/edifier_core_ffi/rust/target/release/libedifier_core_ffi.dylib',
    'packages/edifier_core_ffi/rust/target/debug/libedifier_core_ffi.dylib',
  ];
  for (final rel in candidates) {
    if (File(rel).existsSync()) return rel;
  }
  throw StateError(
      'Compiled Rust library not found. Run cargo build first in packages/edifier_core_ffi/rust');
}

void main() {
  testWidgets('Rust FFI protocol + minimalist UI smoke test',
      (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});
    final rust = EdifierRustCore.forTesting(_findTestRustLibrary());

    // Verify 0xCE Power-Off packet encoding across Dart <-> Rust FFI boundary
    final pkt = rust.buildCommandPacket(EdifierCommandKind.powerOff);
    expect(pkt, equals([0xAA, 0x01, 0xCE, 0x21, 0x92]));

    final controller = AppController(rustOverride: rust);
    await controller.initialize();

    await tester.pumpWidget(W820NBApp(controller: controller));
    expect(find.text('无音频自动关机'), findsOneWidget);
    expect(find.text('15 分钟'), findsOneWidget);

    controller.dispose();
  });
}
