// Firebase settings for push notifications (com.biltora.client).
//
// Fill these in from the Firebase console (Project settings > Your apps), or run
// `flutterfire configure` in this folder to regenerate this file.
// Until they are set, push notifications stay off and the app works normally.
import 'package:firebase_core/firebase_core.dart' show FirebaseOptions;
import 'package:flutter/foundation.dart' show defaultTargetPlatform, kIsWeb, TargetPlatform;

class DefaultFirebaseOptions {
  static FirebaseOptions? get currentPlatform {
    if (kIsWeb) return null;
    return switch (defaultTargetPlatform) {
      TargetPlatform.android => android,
      TargetPlatform.iOS => ios,
      _ => null,
    };
  }

  // Android app "com.biltora.client": values from google-services.json.
  static const FirebaseOptions android = FirebaseOptions(
    apiKey: 'AIzaSyBqQUJcXzuoLJhe30rX6ev9xCKhxNF4PAE',
    appId: '1:197223393425:android:529c3711a4b21c33d43730',
    messagingSenderId: '197223393425',
    projectId: 'biltora',
    storageBucket: 'biltora.firebasestorage.app',
  );

  // iOS app "com.biltora.client": values from GoogleService-Info.plist.
  static const FirebaseOptions? ios = null;
}
