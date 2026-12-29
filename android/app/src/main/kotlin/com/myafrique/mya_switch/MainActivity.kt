package com.myafrique.mya_switch

import android.content.Context
import android.content.Intent
import android.util.Log
import android.view.View
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMessageCodec
import io.flutter.plugin.platform.PlatformView
import io.flutter.plugin.platform.PlatformViewFactory
import com.paypal.android.paymentbuttons.PayPalButton
import com.paypal.android.paymentbuttons.PayPalButtonColor
import com.paypal.android.paymentbuttons.PayPalButtonLabel
import com.paypal.android.paymentbuttons.PaymentButtonShape
import com.paypal.android.paymentbuttons.PaymentButtonSize
import com.paypal.android.corepayments.CoreConfig
import com.paypal.android.corepayments.CoreEnvironment
import com.paypal.android.corepayments.model.TokenType
import com.paypal.android.fraudprotection.PayPalDataCollector
import com.paypal.android.fraudprotection.PayPalDataCollectorRequest
import com.paypal.android.paypalpayments.PayPalClient
import com.paypal.android.paypalpayments.PayPalFinishStartResult
import com.paypal.android.paypalpayments.PayPalPresentAuthChallengeResult
import com.paypal.android.paypalpayments.PayPalUserAction
import com.paypal.android.paypalpayments.ReturnToAppUrlConfig

class MainActivity : FlutterFragmentActivity() {
    companion object {
        private const val TAG = "MainActivity"
    }

    private val methodChannelName = "com.myafrique.mya_switch/paypal"
    private val eventChannelName = "com.myafrique.mya_switch/paypal_events"
    private var paypalClient: PayPalClient? = null
    private var dataCollector: PayPalDataCollector? = null
    private var returnUrlConfig: ReturnToAppUrlConfig? = null
    private var eventSink: EventChannel.EventSink? = null
    private var pendingEvent: Map<String, Any?>? = null
    private var pendingReturnIntent: Intent? = null
    private var lastHandledReturnUri: String? = null
    private var checkoutInFlight = false

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        flutterEngine.platformViewsController.registry.registerViewFactory(
            "mya_switch/paypal_button",
            object : PlatformViewFactory(StandardMessageCodec.INSTANCE) {
                override fun create(context: Context, viewId: Int, args: Any?): PlatformView {
                    val button = PayPalButton(context).apply {
                        color = PayPalButtonColor.GOLD
                        label = PayPalButtonLabel.PAYPAL
                        shape = PaymentButtonShape.PILL
                        size = PaymentButtonSize.LARGE
                        setOnClickListener { this@MainActivity.emit(mapOf("status" to "button_clicked")) }
                    }
                    return object : PlatformView {
                        override fun getView(): View = button
                        override fun dispose() = Unit
                    }
                }
            }
        )
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, methodChannelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "prepare" -> try {
                        val clientId = call.argument<String>("clientId") ?: error("Missing PayPal Client ID")
                        val merchantId = call.argument<String>("merchantId") ?: error("Missing PayPal Merchant ID")
                        val environment = call.argument<String>("environment") ?: "sandbox"
                        val returnUrl = call.argument<String>("returnUrl") ?: error("Missing return URL")
                        val cancelUrl = call.argument<String>("cancelUrl") ?: error("Missing cancel URL")
                        val fallbackUrl = call.argument<String>("fallbackSchemeUrl") ?: "myaswitch://paypal/return"
                        val coreEnvironment = if (environment.equals("live", true)) CoreEnvironment.LIVE else CoreEnvironment.SANDBOX
                        val config = CoreConfig(clientId, merchantId, coreEnvironment)
                        paypalClient = PayPalClient(applicationContext, config)
                        dataCollector = PayPalDataCollector(config)
                        returnUrlConfig = ReturnToAppUrlConfig(returnUrl, cancelUrl, fallbackUrl)
                        Log.i(TAG, "PayPal SDK prepared; pendingReturn=${pendingReturnIntent?.data}")
                        pendingReturnIntent?.let { pending ->
                            if (handlePayPalReturn(pending)) pendingReturnIntent = null
                        }
                        result.success(null)
                    } catch (error: Exception) {
                        Log.e(TAG, "PayPal prepare failed", error)
                        result.error("PAYPAL_PREPARE_FAILED", error.message, null)
                    }
                    "createSession" -> {
                        lastHandledReturnUri = null
                        pendingReturnIntent = null
                        checkoutInFlight = false
                        val client = paypalClient
                        val urlConfig = returnUrlConfig
                        if (client == null || urlConfig == null) {
                            result.error("PAYPAL_NOT_READY", "PayPal is not configured.", null)
                        } else try {
                            client.createPayPalSession(
                                tokenType = TokenType.ORDER_ID,
                                userIdentity = null,
                                urlConfig = urlConfig,
                                userAction = PayPalUserAction.PAY_NOW
                            )
                            result.success(null)
                        } catch (error: Exception) {
                            Log.e(TAG, "PayPal session creation failed", error)
                            result.error("PAYPAL_SESSION_FAILED", error.message, null)
                        }
                    }
                    "collectDeviceData" -> {
                        val collector = dataCollector
                        if (collector == null) {
                            result.error("PAYPAL_NOT_READY", "PayPal risk data collector is not configured.", null)
                        } else {
                            Thread {
                                try {
                                    val metadataId = collector.collectDeviceData(
                                        applicationContext,
                                        PayPalDataCollectorRequest(hasUserLocationConsent = false)
                                    )
                                    runOnUiThread { result.success(metadataId) }
                                } catch (error: Exception) {
                                    runOnUiThread { result.error("PAYPAL_DEVICE_DATA_FAILED", error.message, null) }
                                }
                            }.start()
                        }
                    }
                    "startCheckout" -> {
                        val orderId = call.argument<String>("orderId")
                        val client = paypalClient
                        if (orderId.isNullOrBlank() || client == null) {
                            result.error("PAYPAL_NOT_READY", "PayPal checkout is not ready.", null)
                        } else try {
                            checkoutInFlight = true
                            Log.i(TAG, "Starting PayPal checkout for orderId=$orderId")
                            client.start(this, orderId) { authResult ->
                                when (authResult) {
                                    is PayPalPresentAuthChallengeResult.Success -> {
                                        Log.i(TAG, "PayPal auth challenge presented successfully")
                                    }
                                    is PayPalPresentAuthChallengeResult.Failure -> {
                                        Log.e(TAG, "PayPal auth challenge failed: ${authResult.error.errorDescription}")
                                        checkoutInFlight = false
                                        emit(mapOf("status" to "error", "message" to authResult.error.errorDescription))
                                    }
                                }
                            }
                            result.success(null)
                        } catch (error: Exception) {
                            checkoutInFlight = false
                            Log.e(TAG, "PayPal startCheckout failed", error)
                            result.error("PAYPAL_START_FAILED", error.message, null)
                        }
                    }
                    else -> result.notImplemented()
                }
            }
        EventChannel(flutterEngine.dartExecutor.binaryMessenger, eventChannelName)
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    eventSink = events
                    pendingEvent?.let { events?.success(it); pendingEvent = null }
                }
                override fun onCancel(arguments: Any?) { eventSink = null }
            })
        Log.i(TAG, "Flutter engine configured; initialIntent action=${intent?.action}, data=${intent?.data}")
        handlePayPalReturn(intent)
    }

    override fun onResume() {
        super.onResume()
        Log.i(TAG, "onResume checkoutInFlight=$checkoutInFlight intentAction=${intent?.action} intentData=${intent?.data}")
        // Do not clear checkout state merely because the activity resumed.
        // PayPal may resume the app before its return intent is delivered.
        handlePayPalReturn(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        Log.i(TAG, "onNewIntent action=${intent.action} data=${intent.data} sdkReady=${paypalClient != null}")
        if (!handlePayPalReturn(intent) && paypalClient == null && intent.data != null) {
            pendingReturnIntent = intent
            Log.i(TAG, "Queued PayPal return intent until SDK initialization")
        }
    }

    private fun handlePayPalReturn(intent: Intent?): Boolean {
        val returnUri = intent?.data?.toString() ?: return false
        Log.i(TAG, "handlePayPalReturn uri=$returnUri sdkReady=${paypalClient != null}")
        if (returnUri == lastHandledReturnUri) {
            Log.i(TAG, "Ignoring already completed PayPal return URI")
            return false
        }
        val client = paypalClient
        if (client == null) {
            pendingReturnIntent = intent
            Log.w(TAG, "PayPal return received before SDK initialization; queued")
            return false
        }

        return when (val outcome = client.finishStart(intent)) {
            is PayPalFinishStartResult.Success -> {
                lastHandledReturnUri = returnUri
                pendingReturnIntent = null
                checkoutInFlight = false
                Log.i(TAG, "PayPal finishStart success orderId=${outcome.orderId}")
                emit(mapOf("status" to "success", "orderId" to outcome.orderId, "payerId" to outcome.payerId))
                true
            }
            is PayPalFinishStartResult.Canceled -> {
                lastHandledReturnUri = returnUri
                pendingReturnIntent = null
                checkoutInFlight = false
                Log.i(TAG, "PayPal finishStart cancelled orderId=${outcome.orderId}")
                emit(mapOf("status" to "cancelled", "orderId" to outcome.orderId))
                true
            }
            is PayPalFinishStartResult.Failure -> {
                lastHandledReturnUri = returnUri
                pendingReturnIntent = null
                checkoutInFlight = false
                Log.e(TAG, "PayPal finishStart failure: ${outcome.error.errorDescription}")
                emit(mapOf("status" to "error", "message" to outcome.error.errorDescription))
                true
            }
            PayPalFinishStartResult.NoResult, null -> {
                pendingReturnIntent = intent
                Log.w(TAG, "PayPal finishStart returned NoResult; keeping URI available for retry")
                false
            }
            else -> {
                Log.w(TAG, "PayPal finishStart returned unhandled result: ${outcome::class.java.simpleName}")
                false
            }
        }
    }

    private fun emit(event: Map<String, Any?>) {
        runOnUiThread {
            val sink = eventSink
            if (sink != null) sink.success(event) else pendingEvent = event
        }
    }
}
