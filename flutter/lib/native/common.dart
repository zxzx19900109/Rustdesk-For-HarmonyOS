import 'dart:io';

final isAndroid_ = Platform.isAndroid;
final isIOS_ = Platform.isIOS;
final isWindows_ = Platform.isWindows;
final isMacOS_ = Platform.isMacOS;
final isLinux_ = Platform.isLinux;
// dart:io has no isOhos getter; the OpenHarmony fork of Flutter reports operatingSystem == 'ohos',
// which is the test its own foundation/_platform_io.dart uses to pick TargetPlatform.ohos. Matching
// that spelling keeps the app's idea of the platform and the framework's idea of it in agreement.
final isOhos_ = Platform.operatingSystem == 'ohos';
final isWeb_ = false;
final isWebDesktop_ = false;

final isDesktop_ = Platform.isWindows || Platform.isMacOS || Platform.isLinux;

final isWebOnWindows_ = false;
final isWebOnLinux_ = false;
final isWebOnMacOS_ = false;
