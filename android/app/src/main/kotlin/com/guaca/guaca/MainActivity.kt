package com.guaca.guaca

import io.flutter.embedding.android.FlutterFragmentActivity

// FlutterFragmentActivity (no FlutterActivity): lo exige local_auth para poder
// mostrar el dialogo biometrico (BiometricPrompt necesita FragmentActivity).
class MainActivity : FlutterFragmentActivity()
