# RustDeskHM

RustDesk 的 **HarmonyOS / OpenHarmony 移植分支**：把 RustDesk 的 Rust 核心交叉编译到
`aarch64-unknown-linux-ohos`，在社区维护的 Flutter-for-OpenHarmony（CPF-Flutter）上复用 RustDesk
原有的 Dart UI，产出一个可安装的 HAP。

- 上游基线：RustDesk 1.5.1（`3cb027a`），仓库：<https://github.com/rustdesk/rustdesk>
- 包名：`com.yunsuofabu.rustdeskhm`，应用名：**RustDeskHM**
- 方向：**只做控制端** —— 用鸿蒙手机 / 平板 / 2in1 去远程控制另一台机器；不支持反过来控制鸿蒙设备
- 已在真机验证：连接闭环（ID + 密码 → 远程画面 → 触摸/软键盘输入 → 断开回首页）、跨应用剪贴板粘贴

## 为什么是"控制端"

鸿蒙 NEXT 上做被控端需要截屏与注入输入的**系统级权限**，商店应用拿不到；因此本分支只实现
iOS 那样的"纯控制器"形态，`scrap` 只提供编译所需的空后端。音频、文件传输也不在范围内。

## 真机验证情况

| 能力 | 状态 | 说明 |
|---|---|---|
| 安装、启动、绘制首帧 | 已验证 | 早期白屏已由随包 `libc++_shared.so` 修复 |
| 插件运行时注册 | 已验证 | 包内 `ets/modules.abc` 能查到 6 个插件类，运行无 `MissingPluginException` |
| 连接闭环 | 已验证 | 支持自建 rendezvous/relay 服务器 |
| 软键盘 / 触摸输入 | 已验证 | |
| 断开返回首页 | 已验证 | 修复了移动端 `DesktopTabController` 不存在导致的异常 |
| 跨应用剪贴板粘贴 | 已验证 | 需要签名 Profile 授予 `READ_PASTEBOARD`（见下） |
| 导入服务器配置（粘贴） | 已验证 | 同上 |
| 二维码登录 | 已构建，待真机复核 | 无实时预览；拍照识别或从相册选图识别 |
| 最近会话列表 | 已修复 | 修复了应用目录未初始化的问题，随包待复核 |

## 这个分支对上游做了什么

### 1. 目标平台识别：只认 `target_env = "ohos"`

`aarch64-unknown-linux-ohos` 的 `target_os` 仍然是 `linux`，只有 `target_env` 是 `ohos`：

```
$ rustc --print cfg --target aarch64-unknown-linux-ohos
target_os="linux"
target_env="ohos"
target_family="unix"
```

因此**不能**用 `target_os = "ohos"` 判断，且所有 `target_os = "linux"` 的门控在这里也为真。
本分支按形状把门控分成七类修改（约 1000 处）：

| 类别 | 形态 | 处理 |
|---|---|---|
| 1 | `not(any(android, ios))` | 加入 `target_env = "ohos"` |
| 2 | manifest 里的 `cfg(target_os = "linux")` | 收窄为 `all(linux, not(ohos))` |
| 3 | `.rs` 里的正向 linux 门控 | 同上 |
| 4 | Android 专用分支（JNI / `android_logger` / MediaCodec） | **不继承**，保持 `target_os = "android"` |
| 5 | `not(any(... ios ...))` | 加入 `target_env = "ohos"` |
| 6 | `any(windows, macos, linux)` 中 linux 作为后续项 | 收窄该项 |
| 7 | 正向 linux 门控 + `not(linux)` 兜底 | 让兜底成为补集，避免两边都不命中 |

第 4 类是容易犯的错：鸿蒙没有 Java 层，继承 Android 的 JNI 分支会同时造成重复定义和链接失败。
第 7 类最隐蔽：把 `cfg(linux)` 收窄后，若配对的 `cfg(not(linux))` 不跟着改，函数体会静默变成空实现
（已修 `is_login_wayland`、`is_xfce`、`is_selinux_enforcing` 等）。

### 2. 关闭 WebRTC（无 P2P）

`webrtc` 特性会引入 `nix 0.26`，其中 glibc 形状的 `mqueue` / `aio` / `personality` 等绑定在
OHOS 的 musl 上编不过，且这是依赖图的默认特性，单靠本仓库的清单关不掉。

做法：`libs/hbb_common/src/webrtc_stub.rs` 提供一个同名门面，`WebRTCStream` 含
`Infallible` 字段（类型不可构造），所有构造器返回 `Err`；`stream.rs` 中的 `Stream::WebRTC`
变体始终存在。这样传输选择代码只有一份，构造失败后自动走中继。

`default_stun_servers()` **必须返回非空列表**：`futures_util::select_ok` 在构造空迭代器时直接
断言失败，而 release 配置是 `panic = "abort"`，表现为闪退。

### 3. 内置 rdev

`src/keyboard.rs` 与 `ui_session_interface.rs` 的整条按键管线依赖 `rdev`，但只有它的 Linux 后端
（x11 / epoll / inotify 全局监听）在鸿蒙上不可用。`libs/rdev/` 是 `0904f23` 的内置副本：
- Linux 后端门控为 `all(target_os = "linux", not(target_env = "ohos"))`；
- listen/simulate/display_size 的 `not(any(android, ios))` 加入 `ohos`；
- `codes_conv.rs` 保留在 Linux 路径 —— 纯查表逻辑，控制端需要。

Cargo 不允许同一依赖按目标平台使用不同 source，所以只能整棵内置；这些门控在非鸿蒙平台等价于原代码。

### 4. 控制端采集后端

`libs/scrap/src/common/ohos.rs` 提供 `PixelBuffer` / `Display` / `Capturer` / `SCREEN_SIZE` 等
平台中立代码所需的类型，`Capturer::frame` 返回 `Unsupported`，`fix_quality()` 返回 1。它在
`common/mod.rs` 的分支梯子中位于兜底之前，因此不会落到 Android 的 JNI 实现。

### 5. 音频调用点

`cpal` 的 `not(target_os = "linux")` 块在鸿蒙上为假，但 `src/client.rs` 里的**调用点**没有门控，
于是出现了"字段消失、调用还在"的空分支。已在 `start_audio` 中显式返回"鸿蒙不支持音频播放"，
`keep_existing_stream` 返回 `false`。

### 6. 构建与生成文件

- `build.rs` 不再把 `hbb_common` 作为构建依赖（它会把 OpenSSL / libsodium / protobuf 拖进宿主侧）；
  `gen_version()` 改为本地实现，只需要 `chrono`。
- `src/version.rs`、`src/bridge_generated*.rs`、`flutter/lib/generated_bridge.dart` 是生成文件，
  按上游设计不进 git，新克隆必须先重新生成（见"部署"）。
- 新增 `flutter/ohos_arm64.sh`、`flutter/build_ohos_deps.sh`、`res/vcpkg/ohos/toolchain-ohos.cmake`、
  `res/vcpkg-triplets/arm64-ohos.cmake`，用 vcpkg 交叉编译 libvpx / aom / libyuv / libsodium。

### 7. Dart / Flutter 侧

- 新增平台身份：`isOhos_ = Platform.operatingSystem == 'ohos'`（鸿蒙版 Flutter 就是这么拼的），
  并折进 `isMobile` —— 否则 20 个按 `isMobile` 分流的文件会两边都不命中。
- 打开 `librustdesk.so`：`native_model.dart` 在鸿蒙上按 Android 的方式加载动态库，而不是
  `DynamicLibrary.process()`；应用数据目录改用 `getApplicationSupportDirectory()`。
- `TargetPlatform.ohos` 使所有穷举 switch 编译失败：本仓库内的文件直接补 `default:` 分支；
  `xterm` / `flex_color_picker` / `settings_ui` 以 `flutter/patches/` 下的补丁副本接入。
  **不能写 `case TargetPlatform.ohos:`** —— 这个枚举值只在鸿蒙版 Flutter 里存在，点名会让标准
  Flutter 构建失败。
- 无法适配的插件做最小早退，而不是加保护层：
  - `uni_links`：无 ohos 版，`initUniLinks()` / `listenUniLinks()` 在鸿蒙上直接返回（否则首页崩溃）；
  - `file_picker`：版本差一代，截图对话框的"另存为"在鸿蒙上不渲染；
  - `qr_code_scanner`：`QRView` 的 API 与 1.0.x 不兼容，扫码页不构建相机预览。
- 扫码改为 **纯 Dart `zxing2` + `image_picker`**：相册识图，或拍照（`ImageSource.camera` 交给
  系统相机，应用自身不需要 CAMERA 权限）。
- 升级为移动端形态：`closeConnection()` 不再假设桌面 Tab 控制器存在；鸿蒙不对 Wayland 做键盘门控。

### 8. 鸿蒙工程

`flutter/ohos/` 是完整的 HAP 工程：

- `AppScope/app.json5`：`bundleName = com.yunsuofabu.rustdeskhm`；
- `entry/src/main/module.json5`：`deviceTypes = ["phone", "tablet", "2in1"]`；
- 权限：`ohos.permission.INTERNET`（普通）与 `ohos.permission.READ_PASTEBOARD`（受限）；
- 启动图标是与上游无关的自制图标（`AppScope/resources/base/media/app_icon.png` 等）。

## 修复过的问题

| 症状 | 根因 | 修复 |
|---|---|---|
| 启动后白屏，插件却全部注册成功 | `librustdesk.so` 依赖 `libc++_shared.so`；手工塞 `.so` 绕过了 hvigor 自动打包 C++ 运行时 | 打包时固定从 NDK 复制 `libc++_shared.so` 进 `entry/libs/arm64-v8a/` |
| `hdc install` 报 `9568289 grant request permissions failed` | 受限权限只在 manifest 声明不够，必须出现在 Profile 的 `acls.allowed-acls` | AGC 签发含该 ACL 的 Profile；`READ_PASTEBOARD` 已声明 |
| 其他应用复制后，本应用"粘贴"无反应 | 引擎读剪贴板前请求 `READ_PASTEBOARD`，未声明时 `authResult = 2`，`Clipboard.getData()` 永久挂起 | 声明权限 + Profile 授权；服务器配置导入、终端粘贴一并恢复 |
| "最近会话"永远为空 | 应用目录从未为鸿蒙设置，而 `peer_config_path_ready()` 依赖它，两边互相否决 | 初始化时不再把鸿蒙排除在 `APP_DIR` 赋值之外 |
| 未配置自建服务器时点连接闪退 | WebRTC 桩的 STUN 列表为空，`select_ok` 断言失败；`panic = "abort"` | 返回真实的公共 STUN 列表（四个不同网络） |
| 闪退时 hilog 里没有任何原生输出 | 鸿蒙不转发原生 stderr，且 release 是 abort 而非 unwind | panic 钩子先把消息写入应用目录的 `ohos-panic.log`（再 flush，最后附 backtrace）；同时为鸿蒙开启日志文件 |
| 扫码页无法使用相机 | `qr_code_scanner` 的 ohos 版本 API 不兼容 | 不做相机预览，改用相册选图 + 系统相机拍照识别 |
| 远程页面 `MissingPluginException`，连接闭环整个失败 | `flutter_keyboard_visibility` 无 ohos 后端，`onChange` 一被监听就打开 EventChannel | 切到声明了 ohos 实现的 6.0.0 线 |
| 编译期 `TargetPlatform` switch 不穷举 | 鸿蒙版 Flutter 新增了枚举值 | 用 `default:` 补分支，不点名 `ohos` |
| `aa start` 报 `10106102` | 设备锁屏 | 解锁后启动；安装和日志不受影响 |

## 部署（从源码到真机）

### 0. 需要准备什么

| 组件 | 用途 |
|---|---|
| Linux 构建机（Ubuntu 24.04 / WSL2 均可） | Rust 交叉编译、hvigor 打包、签名都用 Linux 版工具 |
| Rust 1.99+ 与 `aarch64-unknown-linux-ohos` target | 有预编译 std，不需要 nightly |
| OpenHarmony NDK | `clang` / sysroot / `libc++_shared.so` |
| vcpkg | 交叉编译 libvpx / aom / libyuv / libsodium |
| 华为 Command Line Tools 26.x | 内含 HarmonyOS SDK、`hvigorw`、`ohpm`、`hdc`、`hap-sign-tool.jar` |
| CPF-Flutter `3.27.5-ohos-1.0.8` | Dart 3.6.2；插件 ohos 实现的 SDK 下限要求它 |
| AGC 调试证书 + Profile（`.p12` / `.cer` / `.p7b`） | 鸿蒙侧安装的强制要求 |
| Windows 侧 `hdc`（可选） | 手机插在 Windows 上时用它安装；也可以直接用 Linux `hdc` |

> 只能用华为 SDK 打包，不能用公开的 OpenHarmony SDK：`flutter build hap` 找不到
> `HmosSdk` 会直接退出。`HOS_SDK_HOME` 要指向 **`sdk/` 的父级**（即 `.../command-line-tools/sdk`），
> 指向 `sdk/default` 会报 "No Hmos SDK found"。

### 1. 依赖 override（本地文件，按设计不进 git）

`flutter/pubspec_overrides.yaml` 会被 pub 应用到这台机器上的**所有**平台构建，进库会改变
Android / 桌面 / CI 的依赖解析，所以本仓库不提交它。克隆后自行创建：

```yaml
dependency_overrides:
  intl: ^0.19.0
  flutter_plugin_android_lifecycle: 2.0.17
  xterm:
    path: patches/xterm
  flex_color_picker:
    path: patches/flex_color_picker
  settings_ui:
    path: patches/settings_ui
  path_provider:
    git: {url: https://gitcode.com/CPF-Flutter/flutter_packages.git, path: packages/path_provider/path_provider, ref: br_path_provider-v2.1.5_ohos}
  path_provider_ohos:
    git: {url: https://gitcode.com/CPF-Flutter/flutter_packages.git, path: packages/path_provider/path_provider_ohos, ref: br_path_provider-v2.1.5_ohos}
  url_launcher:
    git: {url: https://gitcode.com/CPF-Flutter/flutter_packages.git, path: packages/url_launcher/url_launcher, ref: br_url_launcher-v6.3.2_ohos}
  url_launcher_ohos:
    git: {url: https://gitcode.com/CPF-Flutter/flutter_packages.git, path: packages/url_launcher/url_launcher_ohos, ref: br_url_launcher-v6.3.2_ohos}
  package_info_plus:
    git: {url: https://gitcode.com/CPF-Flutter/flutter_plus_plugins.git, path: packages/package_info_plus/package_info_plus, ref: br_package_info_plus-v9.0.0_ohos}
  wakelock_plus:
    git: {url: https://gitcode.com/CPF-Flutter/fluttertpc_wakelock_plus.git, path: wakelock_plus, ref: 1.4.0-ohos-1.0.0}
  image_picker:
    git: {url: https://gitcode.com/CPF-Flutter/flutter_packages.git, path: packages/image_picker/image_picker, ref: br_image_picker-v1.1.2_ohos}
  image_picker_ohos:
    git: {url: https://gitcode.com/CPF-Flutter/flutter_packages.git, path: packages/image_picker/image_picker_ohos, ref: br_image_picker-v1.1.2_ohos}
  flutter_keyboard_visibility:
    git: {url: https://gitcode.com/CPF-Flutter/fluttertpc_flutter_keyboard_visibility.git, ref: br_3.27}
```

门面包与 `_ohos` 实现包要成对指定：门面自己的 pubspec 会把实现指向另一个组织，而那个组织从国内
不可达。**分支名不等于版本号**，换 ref 前先看包内 `pubspec.yaml` 的 `version:`；另外
`dependency_overrides` 能绕过版本钉，绕不过 Dart SDK 下限。

### 2. 生成桥接文件（Rust ↔ Dart）

这些文件被 gitignore，必须在每台新机器上重新生成一次：

```bash
# 配方与 flutter/run.sh / 上游 CI 一致：Flutter 3.22.3 + codegen 1.80.1（pubspec.yaml 钉的版本）
cargo install flutter_rust_bridge_codegen --version 1.80.1 --features uuid --locked

cd flutter && flutter pub get
flutter_rust_bridge_codegen \
  --rust-input ../src/flutter_ffi.rs \
  --dart-output ./lib/generated_bridge.dart \
  --c-output ./macos/Runner/bridge_generated.h
# generated_bridge.dart 还 part 一个 freezed 文件，需要 build_runner：
dart run build_runner build --delete-conflicting-outputs
```

会在仓库根的 `src/` 与 `flutter/lib/` 下生成
`bridge_generated.rs`、`bridge_generated.io.rs`、`generated_bridge.dart`。
`--c-output` 是上游脚本带的参数，鸿蒙用不到这个头文件，但保持与 CI 一致。

只有改动 `src/flutter_ffi.rs` 里的 FFI 函数签名时才需要重复这一步。

### 3. 交叉编译 C 依赖与 Rust 核心

```bash
export OHOS_NDK_HOME=/path/to/command-line-tools/sdk/default/openharmony/native
export VCPKG_ROOT=/path/to/vcpkg
rustup target add aarch64-unknown-linux-ohos

bash flutter/build_ohos_deps.sh     # 很慢，只需一次
bash flutter/ohos_arm64.sh          # -> target/aarch64-unknown-linux-ohos/release/liblibrustdesk.so
```

`ohos_arm64.sh` 里显式设置了链接器、sysroot、`SODIUM_LIB_DIR` 和 bindgen 的 clang 参数；
不要把 `PKG_CONFIG_SYSROOT_DIR` 设成全局环境变量 —— 宿主与目标的构建脚本共享环境，会连带弄坏宿主侧。

### 4. 打包 HAP

```bash
export HOS_SDK_HOME=/path/to/command-line-tools/sdk     # 父级，不是 sdk/default
export PATH=/path/to/command-line-tools/bin:$PATH
FLUTTER=/path/to/flutter-ohos-3.27/bin/flutter

cd flutter
# 核心与 C++ 运行时必须在打包前放进工程：hvigor 只为自己编译的模块复制运行时
mkdir -p ohos/entry/libs/arm64-v8a
cp ../target/aarch64-unknown-linux-ohos/release/liblibrustdesk.so ohos/entry/libs/arm64-v8a/librustdesk.so
cp $OHOS_NDK_HOME/llvm/lib/aarch64-linux-ohos/libc++_shared.so ohos/entry/libs/arm64-v8a/

$FLUTTER build hap --release
# 产物：ohos/entry/build/default/outputs/default/entry-default-unsigned.hap
```

`--debug` 约 163 MB（Dart 断言 + debug 引擎），`--release` 约 50 MB。

### 5. 签名

需要四样东西：`.p12`（本机生成的密钥库）、`.cer`（AGC 签发的证书）、`.p7b`（Profile，绑定
bundleName 与设备 UDID）、密钥库口令。下面的别名、文件名和路径按你自己的证书替换；
`-compatibleVersion 17` 与 Profile 的 compatible API 一致。

```bash
TOOL=/path/to/command-line-tools/sdk/default/openharmony/toolchains/lib/hap-sign-tool.jar
UNSIGNED=flutter/ohos/entry/build/default/outputs/default/entry-default-unsigned.hap

java -jar "$TOOL" sign-app \
  -mode localSign \
  -keyAlias rustdesk \
  -signAlg SHA256withECDSA \
  -appCertFile signing/rustdesk.cer \
  -profileFile signing/profile.p7b \
  -profileSigned 1 \
  -keystoreFile signing/rustdesk.p12 \
  -keystorePwd "$PW" \
  -keyPwd "$PW" \
  -inFile "$UNSIGNED" \
  -outFile rustdeskhm-signed.hap \
  -compatibleVersion 17 \
  -signCode 1

java -jar "$TOOL" verify-app -inFile rustdeskhm-signed.hap
```

三个硬约束：

1. **bundleName 必须与 Profile 一致**。默认是 `com.yunsuofabu.rustdeskhm`（作者的 AGC 应用）；
   用自己的证书就要同时改 `flutter/ohos/AppScope/app.json5` 并申请对应 bundle 的 Profile，
   否则能签成功、装不上。
2. **设备 UDID 必须在 Profile 里**，否则安装直接被拒。
3. **受限权限必须在 Profile 的 `acls.allowed-acls` 里**。`READ_PASTEBOARD` 就是这一类；
   否则安装报 `9568289`。重新签发 Profile 后记得用**最新**的那份签名。

### 6. USB 安装

```bash
hdc list targets                                            # 有序列号才是在线
hdc install -r rustdeskhm-signed.hap
hdc shell aa start -a EntryAbility -b com.yunsuofabu.rustdeskhm   # 手机需解锁
hdc shell pidof com.yunsuofabu.rustdeskhm                   # 有数字 = 进程活着
hdc uninstall com.yunsuofabu.rustdeskhm
```

三件事缺一不可：开发者模式 + USB 调试已开、UDID 在 Profile 中、启动时屏幕已解锁。

### 7. 出问题先看这里

| 症状 | 处置 |
|---|---|
| 启动白屏 | 检查 `entry/libs/arm64-v8a/` 下是否有 `libc++_shared.so` |
| `9568289 grant request permissions failed` | Profile 未授予受限权限，重新签发后再签 |
| `aa start` 报 `10106102` | 锁屏，解锁即可；安装/日志/截图不受影响 |
| 闪退但 hilog 空白 | 看应用目录下的 `ohos-panic.log`；鸿蒙不转发原生 stderr |
| hilog 里没有崩溃前的内容 | hilog 环形缓冲只有约 40 秒，需要实时流式抓取 |
| `hdc` 说文件不存在 / 路径被改写 | Windows 下用反斜杠路径并设置 `MSYS_NO_PATHCONV=1` |
| `pub get` 卡在 github | git 依赖不走 pub 镜像，需要代理或可达的 gitcode 镜像 |
| 报 `file not found for module version` | 生成文件被同步脚本删了，重跑第 2 步 |
| 想符号化只有偏移量的崩溃 | 临时用 `lto=false, codegen-units=16, debug=1, strip=false` 重编，再用 `addr2line` |

## 已知限制

- **无 P2P**：WebRTC 在鸿蒙上不可用，只能走中继或 UDP 打洞；自建服务器时建议同时部署 relay。
- **无音频、无文件传输**：连接闭环之外的功能未实现。
- **无实时相机预览**：二维码靠拍照或相册图片识别。
- **硬件编解码未接**：当前为软件解码（libvpx + aom），高分辨率下 CPU 占用偏高。
- **平板 / 2in1 只做了声明**，未实测。
- **仅 arm64**：未构建 x86_64 模拟器包。

## 目录

```
src/                    Rust 应用（客户端、会话、FFI）
src/flutter_ffi.rs      Dart 可调用的 FFI 入口
libs/hbb_common/        共享协议 / 传输（含 webrtc_stub.rs）
libs/base/              客户端专用代码
libs/scrap/             屏幕采集（含 ohos.rs 控制端空后端）
libs/rdev/              内置的输入码表与平台实现
flutter/                Flutter UI
flutter/ohos/           鸿蒙 HAP 工程（manifest、图标、权限）
flutter/patches/        为鸿蒙版 Flutter 打了 default: 分支的第三方包副本
flutter/ohos_arm64.sh   交叉编译 Rust 核心
flutter/build_ohos_deps.sh  交叉编译 C 依赖
docs/harmonyos-port.md  移植细节与逐项测量记录
```

## 许可

与上游一致，采用 **AGPL-3.0**，见 [LICENCE](LICENCE)。本项目与 RustDesk 官方无隶属关系；
RustDesk 名称与商标归其所有者。请遵守当地法律，仅用于你拥有或获授权管理的设备。