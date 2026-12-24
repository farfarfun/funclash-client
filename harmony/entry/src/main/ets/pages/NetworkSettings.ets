import { callSettings, NetworkOptions, VpnAddresses } from './PolicyStore';

interface PortCheck {
  port: number;
  available: boolean;
}

@Component
export struct NetworkSettings {
  @Link editing: boolean;
  @Link saved: boolean;
  @State port: string = '';
  @State mtu: string = '';
  @State ipv6: boolean = false;
  @State hijack: boolean = false;
  @State ip4: string = '';
  @State ip6: string = '';
  @State dns4: string = '';
  @State dns6: string = '';
  @State busy: boolean = true;
  @State message: string = '';
  @State loaded: boolean = false;

  aboutToAppear(): void {
    this.load();
  }

  private dir(): string {
    return this.getUIContext().getHostContext()!.filesDir;
  }

  private useAddresses(data: VpnAddresses): void {
    this.ip4 = data.ipv4;
    this.ip6 = data.ipv6;
    this.dns4 = data.dns4;
    this.dns6 = data.dns6;
    this.message = '';
  }

  private async resetAddresses(): Promise<void> {
    this.busy = true;
    try {
      this.useAddresses(await callSettings<VpnAddresses>(this.dir(), { action: 'defaultAddresses' }));
    } catch {
      this.message = 'settings_error';
    } finally {
      this.busy = false;
    }
  }

  private async load(): Promise<void> {
    try {
      const net = await callSettings<NetworkOptions>(this.dir(), { action: 'network' });
      this.port = net.port.toString();
      this.mtu = net.mtu.toString();
      this.ipv6 = net.ipv6;
      this.hijack = net.dnsHijack;
      this.useAddresses(net.addresses);
      this.loaded = true;
    } catch {
      this.message = 'settings_error';
    } finally {
      this.busy = false;
    }
  }

  private async check(next: boolean): Promise<void> {
    if (this.busy) return;
    this.busy = true;
    try {
      const result = await callSettings<PortCheck>(this.dir(), {
        action: next ? 'nextPort' : 'checkPort', port: Number(this.port)
      });
      this.port = result.port.toString();
      this.message = result.available ? 'available' : 'port_in_use';
    } catch (error) {
      this.message = error.message;
    } finally {
      this.busy = false;
    }
  }

  private async save(): Promise<void> {
    if (this.busy) return;
    this.busy = true;
    try {
      await callSettings<NetworkOptions>(this.dir(), {
        action: 'saveNetwork', network: {
          port: Number(this.port), mtu: Number(this.mtu), ipv6: this.ipv6, dnsHijack: this.hijack,
          addresses: { ipv4: this.ip4.trim(), dns4: this.dns4.trim(), ipv6: this.ip6.trim(), dns6: this.dns6.trim() }
        }
      });
      this.saved = true;
      this.editing = false;
    } catch (error) {
      this.message = error.message;
    } finally {
      this.busy = false;
    }
  }

  private notice(): Resource {
    switch (this.message) {
      case 'available': return $r('app.string.portFree');
      case 'port_in_use': return $r('app.string.portBusy');
      case 'no_port': return $r('app.string.noPort');
      case 'invalid_vpn_address': return $r('app.string.vpnInvalidPair');
      case 'vpn_fake_overlap': return $r('app.string.vpnFakeOverlap');
      case 'vpn_route_overlap': return $r('app.string.vpnRouteOverlap');
      case 'invalid_mtu':
      case 'invalid_port':
      case 'invalid_network': return $r('app.string.invalidNetwork');
      default: return $r('app.string.localError');
    }
  }

  build() {
    Scroll() {
      Column({ space: 16 }) {
        Text($r('app.string.networkSettings')).fontSize(22).fontWeight(FontWeight.Bold)
        if (this.loaded) {
          Text($r('app.string.mixedPort'))
          TextInput({ text: this.port }).type(InputType.Number).maxLength(5)
            .onChange((text: string) => { this.port = text; this.message = ''; })
          Row({ space: 10 }) {
            Button($r('app.string.checkPort')).onClick(() => { this.check(false); })
            Button($r('app.string.nextPort')).onClick(() => { this.check(true); })
          }
          Text('MTU · 1280–9000')
          TextInput({ text: this.mtu }).type(InputType.Number).maxLength(4)
            .onChange((text: string) => { this.mtu = text; this.message = ''; })
          Row() {
            Text('IPv6').layoutWeight(1)
            Toggle({ type: ToggleType.Switch, isOn: this.ipv6 })
              .onChange((value: boolean) => { this.ipv6 = value; })
          }.width('100%')
          Row() {
            Text($r('app.string.dnsHijack')).layoutWeight(1)
            Toggle({ type: ToggleType.Switch, isOn: this.hijack })
              .onChange((value: boolean) => { this.hijack = value; })
          }.width('100%')
          Text($r('app.string.vpnAddresses')).fontWeight(FontWeight.Medium)
          Text('IPv4 · /30')
          TextInput({ text: this.ip4 }).maxLength(15).onChange((s: string) => { this.ip4 = s; })
          Text('DNS · IPv4')
          TextInput({ text: this.dns4 }).maxLength(15).onChange((s: string) => { this.dns4 = s; })
          if (this.ipv6) {
            Text('IPv6 · /126')
            TextInput({ text: this.ip6 }).maxLength(39).onChange((s: string) => { this.ip6 = s; })
            Text('DNS · IPv6')
            TextInput({ text: this.dns6 }).maxLength(39).onChange((s: string) => { this.dns6 = s; })
          }
          Button($r('app.string.vpnReset')).onClick(() => { this.resetAddresses(); })
          Text($r('app.string.networkHint')).fontSize(14)
        }
        if (this.message) {
          Text(this.notice()).fontSize(14)
        }
        if (this.loaded) {
          Button($r('app.string.saveNetwork')).onClick(() => { this.save(); })
        }
        Button($r('app.string.cancelEdit')).onClick(() => { this.editing = false; })
      }.width('100%').padding(20).constraintSize({ maxWidth: 540 }).enabled(!this.busy)
    }.height('100%')
  }
}
