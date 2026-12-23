import { callSettings, VpnPlan } from './PolicyStore';
import { connection, vpnExtension, VpnExtensionAbility } from '@kit.NetworkKit';
import { Want } from '@kit.AbilityKit';
import { startLocal, stopLocal, stopVpn } from './LocalHost';
import host from 'libfunclash.so';

export default class FunClashVpn extends VpnExtensionAbility {
  private connection?: vpnExtension.VpnConnection;
  private stopped: boolean = false;
  private static active?: FunClashVpn;
  private session: string = '';
  private closing?: Promise<void>;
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
    this.connect((want.parameters?.['session'] as string) ?? '');
  }

  private async connect(session: string): Promise<void> {
    let reason = 'tunnel';
    this.session = session;
    try {
      if (!session || !(await this.current()) || this.stopped) return;
      const previous = FunClashVpn.active;
      FunClashVpn.active = this;
      if (previous && previous !== this) await previous.shutdown(false);
      if (this.stopped) return;
      const plan = await callSettings<VpnPlan>(this.context.filesDir, { action: 'plan' });
      if (this.stopped) return;
      const connection = vpnExtension.createVpnConnection(this.context);
      let fd: number;
      try {
        fd = await connection.create(plan.vpn);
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
      reason = 'core';
      this.starting = startLocal(this.context.filesDir + '/service', fd, JSON.stringify(plan.network));
      await this.starting;
      if (this.stopped) return;
      this.watchNetwork();
      this.timer = setInterval(() => {
        if (!host.alive()) this.shutdown(true);
      }, 500);
    } catch (error) {
      if (session && !this.stopped) {
        try {
          await callSettings<Object>(this.context.filesDir, {
            action: 'reportFailure', session: session, reason: error.message === 'Profile key unavailable' ? 'key' : reason
          });
        } catch {}
      }
      await this.shutdown(true);
    }
  }

  onDestroy(): void {
    this.shutdown(false);
  }

  private async current(): Promise<boolean> {
    return callSettings<boolean>(this.context.filesDir, { action: 'currentAttempt', session: this.session });
  }

  private shutdown(finish: boolean): Promise<void> {
    if (!this.closing) this.closing = this.release(finish);
    return this.closing;
  }

  private async release(finish: boolean): Promise<void> {
    this.stopped = true;
    clearInterval(this.timer);
    clearTimeout(this.handover);
    try {
      this.network?.unregister(() => {});
    } catch {}
    try {
      if (this.starting) await stopLocal(await this.starting);
    } catch {}
    try {
      await this.connection?.destroy();
    } catch {}
    try {
      if (finish && await this.current() && FunClashVpn.active === this) await stopVpn();
    } catch {}
    if (FunClashVpn.active === this) FunClashVpn.active = undefined;
  }
}
