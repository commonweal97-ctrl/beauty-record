package com.beautyrosha.beauty_record

import androidx.credentials.CreatePublicKeyCredentialRequest
import androidx.credentials.CreatePublicKeyCredentialResponse
import androidx.credentials.CredentialManager
import androidx.credentials.GetCredentialRequest
import androidx.credentials.GetPublicKeyCredentialOption
import androidx.credentials.PublicKeyCredential
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import org.json.JSONObject

class MainActivity : FlutterActivity() {
    private val channelName = "com.beautyrosha/webauthn"

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "register" -> {
                        val options = call.argument<Map<String, Any>>("options")
                        if (options == null) {
                            result.error("INVALID_ARGS", "options required", null)
                            return@setMethodCallHandler
                        }
                        registerPasskey(JSONObject(options), result)
                    }
                    "login" -> {
                        val options = call.argument<Map<String, Any>>("options")
                        if (options == null) {
                            result.error("INVALID_ARGS", "options required", null)
                            return@setMethodCallHandler
                        }
                        loginPasskey(JSONObject(options), result)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun registerPasskey(options: JSONObject, result: MethodChannel.Result) {
        CoroutineScope(Dispatchers.Main).launch {
            try {
                val request = CreatePublicKeyCredentialRequest(
                    requestJson = options.toString(),
                    preferImmediatelyAvailableCredentials = false
                )
                val credentialManager = CredentialManager.create(this@MainActivity)
                val response = credentialManager.createCredential(
                    context = this@MainActivity,
                    request = request
                )
                if (response is CreatePublicKeyCredentialResponse) {
                    val json = JSONObject(response.registrationResponseJson)
                    result.success(jsonToMap(json))
                } else {
                    result.error("UNKNOWN_RESPONSE", "Unexpected response type", null)
                }
            } catch (e: Exception) {
                result.error("REGISTER_ERROR", e.message ?: "register error", null)
            }
        }
    }

    private fun loginPasskey(options: JSONObject, result: MethodChannel.Result) {
        CoroutineScope(Dispatchers.Main).launch {
            try {
                val request = GetCredentialRequest(
                    listOf(GetPublicKeyCredentialOption(options.toString()))
                )
                val credentialManager = CredentialManager.create(this@MainActivity)
                val response = credentialManager.getCredential(
                    context = this@MainActivity,
                    request = request
                )
                val credential = response.credential
                if (credential is PublicKeyCredential) {
                    val json = JSONObject(credential.authenticationResponseJson)
                    result.success(jsonToMap(json))
                } else {
                    result.error("UNKNOWN_CREDENTIAL", "Unexpected credential type", null)
                }
            } catch (e: Exception) {
                result.error("LOGIN_ERROR", e.message ?: "login error", null)
            }
        }
    }

    private fun jsonToMap(json: JSONObject): Map<String, Any?> {
        val map = mutableMapOf<String, Any?>()
        val keys = json.keys()
        while (keys.hasNext()) {
            val key = keys.next()
            val value = json.get(key)
            map[key] = if (value is JSONObject) jsonToMap(value) else value
        }
        return map
    }
}
