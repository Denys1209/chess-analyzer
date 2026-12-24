# Flutter embedding & plugin classes
-keep class io.flutter.app.** { *; }
-keep class io.flutter.plugin.** { *; }
-keep class io.flutter.util.** { *; }
-keep class io.flutter.view.** { *; }
-keep class io.flutter.** { *; }
-keep class io.flutter.plugins.** { *; }
-dontwarn io.flutter.embedding.**
-dontwarn io.flutter.plugin.**

# Keep JNI native method signatures (Flutter engine, sqlite3_flutter_libs, FFI)
-keepclasseswithmembernames,includedescriptorclasses class * {
    native <methods>;
}
-keep class eu.simonbinder.sqlite3_flutter_libs.** { *; }
-dontwarn eu.simonbinder.sqlite3_flutter_libs.**

# Keep app entry point Activity
-keep class com.chessanalyzer.chess_analyzer.MainActivity { *; }
