# Native code of ONNX Runtime (plate reader) uses these classes by name.
-keep class ai.onnxruntime.** { *; }

# Left out on purpose, see build.gradle.kts.
-dontwarn com.google.android.gms.**
