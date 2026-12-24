cmake_minimum_required(VERSION 3.24)
project(bedrock-account VERSION 1.0.0 LANGUAGES CXX)

if(NOT TARGET nlohmann_json::nlohmann_json)
    find_package(nlohmann_json 3.11 CONFIG REQUIRED)
endif()

file(GLOB_RECURSE SOURCE_FILES CONFIGURE_DEPENDS "src/*.hpp" "src/*.cpp")
add_library(bedrock-account STATIC ${SOURCE_FILES})
add_library(bedrock-account::bedrock-account ALIAS bedrock-account)
target_compile_features(bedrock-account PUBLIC cxx_std_23)
target_include_directories(bedrock-account PUBLIC include)
target_compile_definitions(bedrock-account PRIVATE NOMINMAX WIN32_LEAN_AND_MEAN)
target_link_libraries(bedrock-account PRIVATE nlohmann_json::nlohmann_json bcrypt crypt32 ole32 winhttp)

# 方块仓只使用系统默认浏览器。此副本不包含可选的内置登录窗口。
if(PROJECT_IS_TOP_LEVEL)
    include(CTest)
    if(BUILD_TESTING)
        add_executable(login_tests tests/login.cpp)
        target_link_libraries(login_tests PRIVATE bedrock-account nlohmann_json::nlohmann_json bcrypt)
        add_test(NAME login_tests COMMAND login_tests)
    endif()
endif()
