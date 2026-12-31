cmake_minimum_required(VERSION 3.14)
project(runner LANGUAGES CXX)

# Define the application target. To change its name, change BINARY_NAME in the
# top-level CMakeLists.txt, not the value here, or `flutter run` will no longer
# work.
#
# Any new source files that you add to the application should be added here.
add_executable(${BINARY_NAME} WIN32
  "flutter_window.cpp"
  "main.cpp"
  "utils.cpp"
  "win32_window.cpp"
  "${FLUTTER_MANAGED_DIR}/generated_plugin_registrant.cc"
  "Runner.rc"
  "runner.exe.manifest"
)

# Apply the standard set of build settings. This can be removed for applications
# that need different build settings.
apply_standard_settings(${BINARY_NAME})

# Add preprocessor definitions for the build version.
target_compile_definitions(${BINARY_NAME} PRIVATE "FLUTTER_VERSION=\"${FLUTTER_VERSION}\"")
target_compile_definitions(${BINARY_NAME} PRIVATE "FLUTTER_VERSION_MAJOR=${FLUTTER_VERSION_MAJOR}")
target_compile_definitions(${BINARY_NAME} PRIVATE "FLUTTER_VERSION_MINOR=${FLUTTER_VERSION_MINOR}")
target_compile_definitions(${BINARY_NAME} PRIVATE "FLUTTER_VERSION_PATCH=${FLUTTER_VERSION_PATCH}")
target_compile_definitions(${BINARY_NAME} PRIVATE "FLUTTER_VERSION_BUILD=${FLUTTER_VERSION_BUILD}")

# Disable Windows macros that collide with C++ standard library functions.
target_compile_definitions(${BINARY_NAME} PRIVATE "NOMINMAX")

# Add dependency libraries and include directories. Add any application-specific
# dependencies here.
target_link_libraries(${BINARY_NAME} PRIVATE flutter flutter_wrapper_app)
target_link_libraries(${BINARY_NAME} PRIVATE "dwmapi.lib")
target_include_directories(${BINARY_NAME} PRIVATE "${CMAKE_SOURCE_DIR}")

# 通过 Windows 处理资源管理器拖放和系统默认浏览器入口。
target_link_libraries(${BINARY_NAME} PRIVATE shell32 ole32)
add_executable(drop_checks EXCLUDE_FROM_ALL "../../tool/verify_file_drop.cpp")
target_compile_features(drop_checks PRIVATE cxx_std_17)
target_compile_options(drop_checks PRIVATE /utf-8 /EHsc)
target_link_libraries(drop_checks PRIVATE shell32 ole32 user32 uuid)

add_executable(browser_checks EXCLUDE_FROM_ALL "../../tool/verify_portal.cpp")
target_compile_features(browser_checks PRIVATE cxx_std_17)
target_compile_options(browser_checks PRIVATE /utf-8 /EHsc)
target_link_libraries(browser_checks PRIVATE shell32 shlwapi)

# 库与连接层使用 C++23 和异常，独立于 Flutter 运行器的编译选项。
add_library(blockdock_json INTERFACE)
target_include_directories(blockdock_json SYSTEM INTERFACE "${CMAKE_SOURCE_DIR}/vendor/json")
add_library(nlohmann_json::nlohmann_json ALIAS blockdock_json)
add_subdirectory("../vendor/bedrock-account" "${CMAKE_BINARY_DIR}/account-sdk")
target_compile_options(bedrock-account PRIVATE /utf-8 /EHsc /Zc:__cplusplus)
add_executable(account_sdk_checks EXCLUDE_FROM_ALL "../vendor/bedrock-account/tests/login.cpp")
target_compile_options(account_sdk_checks PRIVATE /utf-8 /EHsc /Zc:__cplusplus)
target_link_libraries(account_sdk_checks PRIVATE bedrock-account blockdock_json bcrypt)

add_library(blockdock_market STATIC "market_bridge.cpp" "account_vault.cpp")
target_compile_options(blockdock_market PRIVATE /utf-8 /EHsc /Zc:__cplusplus)
target_compile_definitions(blockdock_market PRIVATE NOMINMAX WIN32_LEAN_AND_MEAN)
target_link_libraries(blockdock_market PRIVATE bedrock-account blockdock_json crypt32 shell32 ole32)
target_link_libraries(${BINARY_NAME} PRIVATE blockdock_market)

# 默认离线校验。只有主动运行 --live 时才会向微软申请登录提示。
add_executable(market_prompt_checks EXCLUDE_FROM_ALL "../../tool/verify_market_prompt.cpp")
target_compile_features(market_prompt_checks PRIVATE cxx_std_23)
target_compile_options(market_prompt_checks PRIVATE /utf-8 /EHsc /Zc:__cplusplus)
target_compile_definitions(market_prompt_checks PRIVATE NOMINMAX WIN32_LEAN_AND_MEAN)
target_link_libraries(market_prompt_checks PRIVATE blockdock_market blockdock_json)

# 该测试注入模拟商城服务，真实调用 Windows 用户级加密。
add_executable(account_storage_checks EXCLUDE_FROM_ALL "../../tool/verify_persistence.cpp" "account_vault.cpp")
target_compile_features(account_storage_checks PRIVATE cxx_std_23)
target_compile_options(account_storage_checks PRIVATE /utf-8 /EHsc /Zc:__cplusplus)
target_compile_definitions(account_storage_checks PRIVATE NOMINMAX WIN32_LEAN_AND_MEAN)
target_link_libraries(account_storage_checks PRIVATE bedrock-account blockdock_json crypt32 shell32 ole32)

# Run the Flutter tool portions of the build. This must not be removed.
add_dependencies(${BINARY_NAME} flutter_assemble)
