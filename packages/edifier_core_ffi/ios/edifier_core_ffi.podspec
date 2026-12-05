Pod::Spec.new do |s|
  s.name             = 'edifier_core_ffi'
  s.version          = '0.1.0'
  s.summary          = 'Rust core engine for Edifier W820NB auto power-off.'
  s.description      = <<-DESC
Cross-platform Rust FFI engine for Edifier protocol and idle audio monitoring.
                       DESC
  s.homepage         = 'https://github.com/Blueanr'
  s.license          = { :file => '../LICENSE' }
  s.author           = { 'Blueanr' => 'blueanc@qq.com' }

  s.source           = { :path => '.' }
  s.source_files     = 'Classes/**/*'
  s.frameworks       = 'Foundation', 'AVFoundation', 'UIKit'
  s.dependency 'Flutter'
  s.platform = :ios, '15.0'

  s.script_phase = {
    :name => 'Build Rust library',
    :script => 'bash "$PODS_TARGET_SRCROOT/../cargokit/build_pod.sh" ../rust edifier_core_ffi',
    :execution_position => :before_compile,
    :output_files => ["${PODS_CONFIGURATION_BUILD_DIR}/edifier_core_ffi/libedifier_core_ffi.a"],
    :always_out_of_date => '1'
  }
  s.pod_target_xcconfig = {
    'DEFINES_MODULE' => 'YES',
    'EXCLUDED_ARCHS[sdk=iphonesimulator*]' => 'i386',
    'OTHER_LDFLAGS' => '-force_load "${PODS_CONFIGURATION_BUILD_DIR}/edifier_core_ffi/libedifier_core_ffi.a"'
  }
  s.swift_version = '5.0'
end
