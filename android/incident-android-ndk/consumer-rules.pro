# IncidentSDK.init finds the module by reflection and the JNI symbols are looked up by name,
# so R8 must neither strip nor rename them.
-keep class dev.incident.android.ndk.IncidentNative { public static *** start(...); native <methods>; }
