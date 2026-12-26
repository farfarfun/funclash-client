package com.farfarfun.funclash.core

import org.json.JSONObject
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicLong
import kotlin.concurrent.thread

object Core {
    private val workers = Executors.newFixedThreadPool(8)
    private val sequence = AtomicLong()

    @Volatile
    private var listener: ((String?) -> Unit)? = null

    init {
        System.loadLibrary("funclash_core")
        thread(name = "FunRoute events", isDaemon = true) {
            while (true) {
                val event = nextEvent() ?: break
                runCatching { listener?.invoke(event.decodeToString()) }
            }
        }
    }

    private external fun invoke(data: ByteArray, sequence: Long): ByteArray
    private external fun nextEvent(): ByteArray?
    external fun startTun(fd: Int, mtu: Int, ipv6: Boolean, hijack: Boolean, addresses: ByteArray): Boolean
    external fun stopTun()

    private fun call(method: String, args: Any? = null): Any {
        val call = JSONObject().put("method", method).put("arguments", args)
        val reply = invoke(call.toString().encodeToByteArray(), sequence.incrementAndGet())
        val response = JSONObject(reply.decodeToString())
        response.optJSONObject("error")?.let { error(it.getString("message")) }
        return response.get("result")
    }

    fun invokeMethod(data: String, cb: (ByteArray?) -> Unit) {
        val revision = sequence.incrementAndGet()
        workers.execute { cb(runCatching { invoke(data.encodeToByteArray(), revision) }.getOrNull()) }
    }

    fun updateEventListener(callback: ((String?) -> Unit)?) {
        listener = callback
    }

    fun quickSetup(initParamsString: String, setupParamsString: String, callback: (String?) -> Unit) {
        workers.execute {
            val result = runCatching {
                check(call("initClash", JSONObject(initParamsString)) == true)
                val message = call("setupConfig", JSONObject(setupParamsString)).toString()
                if (message.isEmpty()) startListener()
                message
            }
            callback(result.getOrElse { it.message ?: it.toString() })
        }
    }

    fun forceGC() { workers.execute { runCatching { call("forceGc") } } }

    fun updateDNS(dns: String) { workers.execute { runCatching { call("updateDns", dns) } } }

    fun resetNetwork() {
        workers.execute {
            runCatching {
                call("closeConnections")
                call("resetConnections")
            }
        }
    }

    fun vpnStartup(): JSONObject =
        call("networkReview", JSONObject().put("action", "vpnStartup")) as JSONObject

    fun startListener() { check(call("startListener") == true) }
    fun stopListener() { check(call("stopListener") == true) }
    fun getTraffic(onlyStatisticsProxy: Boolean) = call("getTraffic", onlyStatisticsProxy).toString()
    fun getTotalTraffic(onlyStatisticsProxy: Boolean) = call("getTotalTraffic", onlyStatisticsProxy).toString()
}
