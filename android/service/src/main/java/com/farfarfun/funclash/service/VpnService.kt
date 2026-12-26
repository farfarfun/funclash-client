package com.farfarfun.funclash.service

import android.content.Intent
import android.content.pm.PackageManager
import android.net.ProxyInfo
import android.os.Binder
import android.os.Build
import android.os.IBinder
import com.farfarfun.funclash.common.AccessControlMode
import com.farfarfun.funclash.common.GlobalState
import com.farfarfun.funclash.common.R as CommonR
import com.farfarfun.funclash.core.Core
import com.farfarfun.funclash.service.models.VpnOptions
import com.farfarfun.funclash.service.models.forStartup
import com.farfarfun.funclash.service.models.tunOptions
import com.farfarfun.funclash.service.models.getIpv4RouteAddress
import com.farfarfun.funclash.service.models.getIpv6RouteAddress
import com.farfarfun.funclash.service.models.toCIDR
import com.farfarfun.funclash.service.models.tunMtu
import com.farfarfun.funclash.service.modules.ServiceModules
import android.net.VpnService as SystemVpnService

class VpnService : SystemVpnService(), ManagedService {
    private val modules = ServiceModules(this)
    private val binder = LocalBinder()
    private val tunLock = Any()
    private var tunRunning = false

    override fun onDestroy() {
        try {
            cleanup()
        } finally {
            super.onDestroy()
        }
    }

    override fun onLowMemory() {
        Core.forceGC()
        super.onLowMemory()
    }

    override fun onTrimMemory(level: Int) {
        trimCoreMemory(level)
        super.onTrimMemory(level)
    }

    inner class LocalBinder : Binder() {
        val service: VpnService
            get() = this@VpnService
    }

    override fun onBind(intent: Intent): IBinder? =
        if (intent.action == SystemVpnService.SERVICE_INTERFACE) {
            super.onBind(intent)
        } else {
            binder
        }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        // Android starts always-on VPN through this callback instead of FunClash's bound-service
        // path. Notify the app layer so it can restore Core and fully initialize the VPN service.
        notifyVpnStartRequested()
        return super.onStartCommand(intent, flags, startId)
    }

    override fun onRevoke() {
        stop()
        notifyVpnRevoked()
    }

    private fun handleStart(saved: VpnOptions) {
        val runtime = Core.vpnStartup()
        val options = saved.forStartup(runtime.optInt("port"), runtime.getBoolean("implicitGlobal"))
        val settings = options.tunOptions.encodeToByteArray()
        val fd = with(Builder()) {
            addAddressAndRoutes(options)
            addDnsServers(options)
            setMtu(options.tunMtu)
            configureAccessControl(options)
            setSession(getString(CommonR.string.app_name))
            setBlocking(false)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                setMetered(false)
            }
            if (options.allowBypass) {
                allowBypass()
            }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q && options.systemProxy) {
                GlobalState.log("Enable VPN HTTP proxy")
                setHttpProxy(
                    ProxyInfo.buildDirectProxy(
                        LOCAL_HOST,
                        options.port,
                        options.bypassDomain,
                    ),
                )
            }
            establish()?.detachFd()
                ?: error("VPN establishment was rejected by the system")
        }
        synchronized(tunLock) {
            tunRunning = true
            try {
                check(Core.startTun(fd, options.tunMtu, options.ipv6, options.dnsHijacking, settings)) {
                    "Core rejected the tun file descriptor"
                }
            } catch (error: Exception) {
                stopTunLocked()
                throw error
            }
        }
    }

    private fun Builder.addAddressAndRoutes(options: VpnOptions) {
        val ipv4Address = "${options.addresses?.get("ipv4") ?: IPV4_ADDRESS}/30".toCIDR()
        addAddress(ipv4Address.address, ipv4Address.prefixLength)
        val ipv4 = options.getIpv4RouteAddress()
        val ipv6 = if (options.ipv6) options.getIpv6RouteAddress() else emptyList()
        require(ipv4.isNotEmpty() || ipv6.isNotEmpty()) { "No VPN routes remain" }
        ipv4.forEach { addRoute(it.address, it.prefixLength) }
        if (options.ipv6) {
            val ipv6Address = "${options.addresses?.get("ipv6") ?: IPV6_ADDRESS}/126".toCIDR()
            addAddress(ipv6Address.address, ipv6Address.prefixLength)
            ipv6.forEach { addRoute(it.address, it.prefixLength) }
        }
    }

    private fun Builder.addDnsServers(options: VpnOptions) {
        val dns4 = options.addresses?.get("dns4") ?: DNS
        addDnsServer(dns4)
        addRoute(dns4, 32)
        if (options.ipv6) {
            val dns6 = options.addresses?.get("dns6") ?: DNS6
            addDnsServer(dns6)
            addRoute(dns6, 128)
        }
    }

    private fun Builder.configureAccessControl(options: VpnOptions) {
        val accessControl = options.accessControlProps
        // FunRoute opens its own outbound sockets, which must never re-enter this VPN.
        if (accessControl.enable && accessControl.mode == AccessControlMode.ACCEPT_SELECTED) {
            var allowed = false
            for (name in accessControl.acceptList - packageName) {
                try {
                    addAllowedApplication(name)
                    allowed = true
                } catch (_: PackageManager.NameNotFoundException) {
                    GlobalState.log("Access control skipped an uninstalled package: $name")
                }
            }
            check(allowed) { "VPN allowlist has no installed applications" }
        } else {
            addDisallowedApplication(packageName)
            if (accessControl.enable) {
                (accessControl.rejectList - packageName).forEach { name ->
                    addApplication(name, ::addDisallowedApplication)
                }
            }
        }
    }

    // A selected package that was uninstalled since must not veto the whole tunnel.
    private fun addApplication(name: String, add: (String) -> Builder) {
        try {
            add(name)
        } catch (_: PackageManager.NameNotFoundException) {
            GlobalState.log("Access control skipped an uninstalled package: $name")
        }
    }

    override fun start() {
        try {
            modules.start()
            handleStart(requireNotNull(ServiceConfig.vpnOptions) { "VPN options are missing" })
        } catch (error: Exception) {
            stop()
            throw error
        }
    }

    override fun stop() {
        try {
            cleanup()
        } finally {
            stopSelf()
        }
    }

    private fun cleanup() {
        try {
            modules.stop()
        } finally {
            stopTun()
        }
    }

    private fun stopTun() = synchronized(tunLock) {
        stopTunLocked()
    }

    private fun stopTunLocked() {
        if (tunRunning) {
            Core.stopTun()
            tunRunning = false
        }
    }

    companion object {
        private const val IPV4_ADDRESS = "198.18.0.1"
        private const val IPV6_ADDRESS = "fdfe:dcba:9876::1"
        private const val DNS = "198.18.0.2"
        private const val DNS6 = "fdfe:dcba:9876::2"
        private const val LOCAL_HOST = "127.0.0.1"
    }
}
