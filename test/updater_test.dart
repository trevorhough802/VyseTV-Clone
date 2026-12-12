import 'package:cinevora/core/updater.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('reads build numbers from release tags', () {
    expect(buildFromTag('v1.0.0-build.12'), 12);
    expect(buildFromTag('v2.1.0'), isNull);
  });

  test('picks the right release file per platform', () {
    const names = [
      'Cinevora-Setup.exe',
      'Cinevora-windows-x64.zip',
      'Cinevora-android-universal.apk',
      'Cinevora-android-arm64.apk',
      'Cinevora-linux-x64.tar.gz',
      'Cinevora-macos.zip',
      'Cinevora-ios-unsigned.ipa',
    ];
    expect(assetFor('windows', names), 'Cinevora-Setup.exe');
    expect(
      assetFor('windows', names, installed: false),
      'Cinevora-windows-x64.zip',
    );
    expect(assetFor('android', names), 'Cinevora-android-universal.apk');
    expect(assetFor('linux', names), 'Cinevora-linux-x64.tar.gz');
    expect(assetFor('macos', names), 'Cinevora-macos.zip');
    expect(assetFor('ios', names), isNull);
  });
}
