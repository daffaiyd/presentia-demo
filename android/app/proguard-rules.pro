# Aturan R8 untuk build release.
#
# ML Kit membuat komponennya (FaceRegistrar, CommonComponentRegistrar, VisionCommonRegistrar, ...) lewat
# refleksi. Tanpa aturan ini R8 membuang konstruktornya, deteksi wajah gagal dimulai, dan setiap frame
# kamera berakhir dengan "InputImageConverterError". Build debug tidak dipendekkan, jadi masalah ini
# hanya muncul di release.
-keep class com.google.mlkit.** { *; }
-keep class com.google.android.gms.internal.mlkit_vision_face** { *; }
-keep class com.google.android.gms.internal.mlkit_vision_common** { *; }
-keep class com.google.android.gms.internal.mlkit_common** { *; }
-keep class * implements com.google.firebase.components.ComponentRegistrar { <init>(); }

# TensorFlow Lite (MobileFaceNet untuk pencocokan wajah).
-keep class org.tensorflow.lite.** { *; }
-dontwarn org.tensorflow.lite.**
