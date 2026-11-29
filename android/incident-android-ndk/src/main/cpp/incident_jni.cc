#include <jni.h>

#include <string>
#include <vector>

#include "incident_native.h"

namespace {

// A null jstring cannot be a valid path or version, so callers map it to EINVAL.
bool Utf(JNIEnv* env, jstring s, std::string* out) {
  if (s == nullptr) return false;
  const char* chars = env->GetStringUTFChars(s, nullptr);
  if (chars == nullptr) return false;
  out->assign(chars);
  env->ReleaseStringUTFChars(s, chars);
  return true;
}

void Collect(void* user, const char* uuid, const char* path, int64_t created_at_ms,
             const char* app_version, const char* commit_sha) {
  auto* out = static_cast<std::vector<std::string>*>(user);
  out->insert(out->end(), {uuid, path, std::to_string(created_at_ms), app_version, commit_sha});
}

}  // namespace

extern "C" {

JNIEXPORT jint JNICALL Java_dev_incident_android_ndk_IncidentNative_nativeStart(
    JNIEnv* env, jclass, jstring handler_path, jstring database_dir, jstring app_version,
    jstring commit_sha) {
  std::string handler, database, version, sha;
  if (!Utf(env, handler_path, &handler) || !Utf(env, database_dir, &database) ||
      !Utf(env, app_version, &version) || !Utf(env, commit_sha, &sha)) {
    return INCIDENT_NATIVE_EINVAL;
  }
  // Uploads happen in Kotlin, so the core gets no endpoint and no token.
  incident_native_config config = {"", "", version.c_str(), sha.c_str(), "android",
                                   database.c_str(), handler.c_str()};
  return incident_native_start(&config);
}

// Five strings per report: uuid, path, createdAtMs, appVersion, commitSha. Null on failure.
JNIEXPORT jobjectArray JNICALL
Java_dev_incident_android_ndk_IncidentNative_nativePending(JNIEnv* env, jclass) {
  std::vector<std::string> fields;
  if (incident_native_for_each_pending(Collect, &fields) < 0) return nullptr;
  jclass string_class = env->FindClass("java/lang/String");
  jobjectArray result = env->NewObjectArray(static_cast<jsize>(fields.size()), string_class, nullptr);
  if (result == nullptr) return nullptr;
  for (size_t i = 0; i < fields.size(); ++i) {
    jstring s = env->NewStringUTF(fields[i].c_str());
    if (s == nullptr) return nullptr;
    env->SetObjectArrayElement(result, static_cast<jsize>(i), s);
    env->DeleteLocalRef(s);
  }
  return result;
}

JNIEXPORT jint JNICALL Java_dev_incident_android_ndk_IncidentNative_nativeDelete(
    JNIEnv* env, jclass, jstring uuid) {
  std::string id;
  if (!Utf(env, uuid, &id)) return INCIDENT_NATIVE_EINVAL;
  return incident_native_delete(id.c_str());
}

}  // extern "C"
