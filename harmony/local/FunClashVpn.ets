import { readPolicy } from './PolicyStore';
import { connection, vpnExtension, VpnExtensionAbility } from '@kit.NetworkKit';
import { Want } from '@kit.AbilityKit';
import { startLocal, stopLocal, stopVpn, vpnWant } from './LocalHost';
import host from 'libfunclash.so';

function defaultRoute(address: string, family: number): vpnExtension.RouteInfo {
  return {
    interface: 'vpn-tun',
    destination: { address: { address: address, family: family }, prefixLength: 0 },
    gateway: { address: address, family: family },
    hasGateway: false,
    isDefaultRoute: true
  };
}

export default class FunClashVpn extends VpnExtensionAbility {
  private connection?: vpnExtension.VpnConnection;
  private stopped: boolean = false;
  private started: boolean = false;
  private starting?: Promise<string>;
  private timer: number = -1;
  private network?: connection.NetConnection;
  private handover: number = -1;

  private watchNetwork(): void {
    try {
      const network = connection.createNetConnection();
      let current = -1;
      let lost = false;
      network.on('netLost', (net: connection.NetHandle) => {
        if (this.stopped || net.netId !== current) return;
        lost = true;
        clearTimeout(this.handover);
      });
      network.on('netAvailable', (net: connection.NetHandle) => {
        if (this.stopped || (!lost && current === net.netId)) return;
        const changed = current !== -1;
        current = net.netId;
        lost = false;
        if (!changed) return;
        clearTimeout(this.handover);
        this.handover = setTimeout(() => {
          if (!this.stopped && !lost) host.networkChanged();
        }, 800);
      });
      network.register((error) => {
        if (error) return;
        if (this.stopped) {
          try {
            network.unregister(() => {});
          } catch {}
        } else {
          this.network = network;
        }
      });
    } catch {
      console.warn('Network change monitoring unavailable');
    }
  }

  onCreate(want: Want): void {
    this.connect();
  }

  private async connect(): Promise<void> {
    try {
      const policy = readPolicy(this.context.filesDir);
      const config: vpnExtension.VpnConfig = {
        addresses: [
          { address: { address: '198.18.0.1', family: 1 }, prefixLength: 30 },
          { address: { address: 'fdfe:dcba:9876::1', family: 2 }, prefixLength: 126 }
        ],
        routes: [defaultRoute('0.0.0.0', 1), defaultRoute('::', 2)],
        dnsAddresses: ['198.18.0.2'],
        mtu: 1400,
        isIPv4Accepted: true,
        isIPv6Accepted: true,
        isBlocking: false
      };
      if (policy.mode === 'only') {
        config.trustedApplications = policy.allow;
      } else {
        config.blockedApplications = [vpnWant.bundleName!].concat(policy.mode === 'bypass' ? policy.bypass : []);
      }
      const connection = vpnExtension.createVpnConnection(this.context);
      let fd: number;
      try {
        fd = await connection.create(config);
      } catch {
        await connection.destroy();
        throw new Error('VPN creation failed');
      }
      if (this.stopped) {
        await connection.destroy();
        return;
      }
      this.connection = connection;
      if (fd < 3) throw new Error('Invalid VPN descriptor');
      this.starting = startLocal(this.context.filesDir + '/service', fd);
      await this.starting;
      if (this.stopped) {
        await stopLocal();
        return;
      }
      this.started = true;
      this.watchNetwork();
      this.timer = setInterval(() => {
        if (!host.alive()) this.shutdown(true);
      }, 500);
    } catch {
      await this.shutdown(true);
    }
  }

  onDestroy(): void {
    this.shutdown(false);
  }

  private async shutdown(finish: boolean): Promise<void> {
    if (this.stopped) return;
    this.stopped = true;
    clearInterval(this.timer);
    clearTimeout(this.handover);
    try {
      this.network?.unregister(() => {});
    } catch {}
    try {
      await this.starting;
    } catch {}
    try {
      await this.connection?.destroy();
    } catch {}
    if (this.started) {
      try {
        await stopLocal();
      } catch {}
    }
    if (finish) {
      try {
        await stopVpn();
      } catch {}
    }
  }
}
