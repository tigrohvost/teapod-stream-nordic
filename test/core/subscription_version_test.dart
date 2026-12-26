import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:teapodstream/core/constants/app_constants.dart';
import 'package:teapodstream/main.dart' show loadAppVersion;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  void mockVersion(String version) {
    PackageInfo.setMockInitialValues(
      appName: 'TeapodStream',
      packageName: 'com.example.teapod',
      version: version,
      buildNumber: '12345',
      buildSignature: '',
    );
  }

  setUp(() {
    AppConstants.appVersion = 'unknown';
    AppConstants.xrayCoreVersion = '9.8.7';
  });

  test('subscription User-Agent uses the installed package version', () async {
    mockVersion('2.3.4-phone');
    expect(
      AppConstants.subscriptionUserAgent,
      startsWith('TeapodStream/unknown '),
    );
    await loadAppVersion();
    expect(
      AppConstants.subscriptionUserAgent,
      'TeapodStream/2.3.4-phone (Android; XrayNG-compatible) Xray-core/9.8.7',
    );
  });

  test('missing or malformed metadata leaves a usable fallback', () async {
    for (final value in ['', '  ', '1.2.3\ninvalid']) {
      mockVersion(value);
      await loadAppVersion();
      expect(
        AppConstants.subscriptionUserAgent,
        startsWith('TeapodStream/unknown '),
      );
    }
  });
}
