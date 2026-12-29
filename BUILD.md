# 构建  Build

使用 Flutter 3.50.4、Dart 3.14.4、CMake 3.24+ 和支持 C++23 的 Visual Studio 桌面开发工具。
Use Flutter 3.50.4, Dart 3.14.4, CMake 3.24+ and Visual Studio with Desktop development for C++ and C++23 support.

```powershell
flutter pub get
dart analyze lib test tool
flutter test
flutter build windows --release
```

源码默认使用手动登录配置。构建免配置登录版时，请为自己的应用注册支持个人微软账号的公共客户端并启用设备代码流。在构建命令中追加 `--dart-define=BLOCKDOCK_CLIENT_ID=<client-id>`。客户端 ID 可从程序中读取，切勿传入密钥或令牌。Xbox 和商城访问取决于服务授权。

Source builds use manual sign-in settings by default. To preconfigure sign-in, register your own public client for personal Microsoft accounts, enable the device code flow and append `--dart-define=BLOCKDOCK_CLIENT_ID=<client-id>` to the build command. The client ID is visible in the binary. Never supply secrets or tokens. Xbox and Marketplace access depends on service authorization.

[Microsoft Entra](https://learn.microsoft.com/entra/identity-platform/scenario-desktop-app-configuration) &emsp; [bedrock-account](windows/vendor/bedrock-account/LICENSE) &emsp; [nlohmann/json](windows/vendor/json/LICENSE.MIT)
