cmake_minimum_required(VERSION 3.16)

if(EXISTS "${CMAKE_CURRENT_SOURCE_DIR}/Brand.cmake")
    include("${CMAKE_CURRENT_SOURCE_DIR}/Brand.cmake")
else()
    set(APP_NAME "TendenciApp" CACHE STRING "CMake project/target/QML URI")
    set(APP_DISPLAY_NAME "Tendenci App" CACHE STRING "Human-readable app name")
    set(APP_VAULT_JNI_CLASS "com/example/app/CredentialVaultBridge" CACHE STRING "JNI slash path")
endif()

project(${APP_NAME} VERSION 0.1 LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)

find_package(Qt6 REQUIRED COMPONENTS Quick Network WebView)

qt_standard_project_setup(REQUIRES 6.5)

set(APP_TARGET "app${APP_NAME}")
qt_add_executable(${APP_TARGET}
    main.cpp
    ApiClient.h
    ApiClient.cpp
    CredentialVault.h
    CredentialVault.cpp
)

set_target_properties(${APP_TARGET} PROPERTIES
    QT_ANDROID_APP_NAME "${APP_DISPLAY_NAME}"
    QT_ANDROID_PACKAGE_SOURCE_DIR "${CMAKE_CURRENT_SOURCE_DIR}/android/src"
    QT_ANDROID_APP_ICON "@mipmap/icon"
)

set_source_files_properties(BrandTheme.qml
    PROPERTIES QT_QML_SINGLETON_TYPE TRUE)

qt_add_qml_module(${APP_TARGET}
    URI Tendenci
    VERSION 1.0
    QML_FILES
        Main.qml
        EventsPage.qml
        ChatPage.qml
        RegistrationsPage.qml
        BrandTheme.qml
        EventAgendaRow.qml
        PullToRefresh.qml
)

target_compile_definitions(${APP_TARGET} PRIVATE
    APP_QML_URI="${APP_NAME}"
)

target_link_libraries(${APP_TARGET} PRIVATE
    Qt6::Quick
    Qt6::Network
    Qt6::WebView
)

if(IOS)
    set(IOS_INFO_PLIST_GENERATED "${CMAKE_CURRENT_BINARY_DIR}/ios/Info.plist")
    configure_file(
        "${CMAKE_CURRENT_SOURCE_DIR}/ios/Info.plist.template"
        "${IOS_INFO_PLIST_GENERATED}"
        @ONLY
    )

    set_target_properties(${APP_TARGET} PROPERTIES
        MACOSX_BUNDLE TRUE
        MACOSX_BUNDLE_BUNDLE_NAME "${APP_DISPLAY_NAME}"
        MACOSX_BUNDLE_GUI_IDENTIFIER "${APP_BUNDLE_ID}"
        MACOSX_BUNDLE_INFO_PLIST "${IOS_INFO_PLIST_GENERATED}"
        XCODE_ATTRIBUTE_PRODUCT_BUNDLE_IDENTIFIER "${APP_BUNDLE_ID}"
        XCODE_ATTRIBUTE_CODE_SIGN_STYLE "Automatic"
    )

    target_link_libraries(${APP_TARGET} PRIVATE
        "-framework LocalAuthentication"
        "-framework Security"
    )
endif()

if(ANDROID)
    include(FetchContent)
    FetchContent_Declare(
        android_openssl
        DOWNLOAD_EXTRACT_TIMESTAMP true
        URL https://github.com/KDAB/android_openssl/archive/refs/heads/master.zip
    )
    FetchContent_MakeAvailable(android_openssl)
    include(${android_openssl_SOURCE_DIR}/android_openssl.cmake)

    if (ANDROID)
        add_android_openssl_libraries(${APP_TARGET})
    endif()

    set_property(TARGET ${APP_TARGET} PROPERTY QT_ANDROID_PACKAGE_SOURCE_DIR "${CMAKE_CURRENT_SOURCE_DIR}/android")
endif()