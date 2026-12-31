# tendenci_app
A mobile app built in Qt to work with a tendenci website

There are a number of files that you need to copy and customise for you own usage
- DefaultBrandTheme.qml -> BrandTheme.qml
- DefaultBrand.cmake -> Brand.cmake

For Android, there are additionally:
- android/DefaultAndroidManifest -> android/AndroidManifest.xml
    Change package="com.example.app" to your app string
    Change android:theme="@style/Theme.Example.Splash" to your liking
    Add android/res and associated icons and splash screen.
- android/default-styles.xml -> android/res/styles.xml
    Add your own icons into each of the android/res/mipmap-<type> folders

For iOS, there is additionally:
- add ios/Assets.xcassets/AppIcon.appiconset/icon-1024.png

On your tendenci server, you need to make 3 changes (your website will need to be restarted):
- Add `'app_json'` to INSTALLED_APPS in settings.py
- Add `re_path(r'^json/', include('app_json.urls')),` to urls.py
- Copy the `app_json` folder in webServer to the same directory as your tendenci conf folder
