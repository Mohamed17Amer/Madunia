# TensorFlow Lite (face login): the optional GPU delegate is not bundled.
-dontwarn org.tensorflow.lite.gpu.**
-keep class org.tensorflow.lite.** { *; }

# ML Kit face detection: optional language-specific text models are not used.
-dontwarn com.google.mlkit.vision.text.**
