import { Dashboard } from './Dashboard';
import { NetworkSettings } from './NetworkSettings';
import { Attempt, callSettings, NetworkOptions, Startup } from './PolicyStore';
import { AppPicker } from './AppPicker';
import { webview } from '@kit.ArkWeb';
import { isPairingLink, localOrigin, panelPath } from './Panel';
import { hasLocalHost, hasProfileStore, requestVpn, startLocal, stopLocal, stopVpn, vpnPanel } from './LocalHost';
import { url } from '@kit.ArkTS';

function panelOrigin(link: string): string {
  if (!isPairingLink(link)) return '';
  try {
    const address = url.URL.parseURL(link);
    return address.origin;
  } catch {
    return '';
  }
}

function mimeType(path: string): string {
  switch (path.substring(path.lastIndexOf('.') + 1)) {
    case 'html': return 'text/html';
    case 'js': return 'application/javascript';
    case 'wasm': return 'application/wasm';
    case 'json': return 'application/json';
    case 'png': return 'image/png';
    case 'svg': return 'image/svg+xml';
    case 'ttf': return 'font/ttf';
    default: return 'application/octet-stream';
  }
}

@Entry
@Component
struct Index {
  @State link: string = '';
  @State origin: string = '';
  @State invalid: boolean = false;
  private controller: webview.WebviewController = new webview.WebviewController();

  @State local: boolean = false;
  @State busy: boolean = false;
  @State failed: boolean = false;
  private leaving: boolean = false;
  @State vpn: boolean = false;
  @State vpnFailed: boolean = false;
  private monitor: number = -1;
  private cancelled: boolean = false;
  @State requesting: boolean = false;

  @State setup: boolean = false;
  @State missingProfile: boolean = false;
  @State active: boolean = false;
  @State networkEditing: boolean = false;
  @State localPort: number = 0;
  @State editing: boolean = false;
  @State cancelPolicy: boolean = false;
  @State policySaved: boolean = false;
  @State remoteExpanded: boolean = false;
  @State interrupted: boolean = false;
  @State startError: string = '';
  @State visible: boolean = false;
  private generation: number = 0;
  private resumeStart?: () => void;

  onPageShow(): void {
    this.leaving = false;
    this.visible = true;
    this.resumeStart?.();
    this.resumeStart = undefined;
    this.checkSetup();
    this.watchSession();
  }

  onPageHide(): void {
    this.visible = false;
    this.generation++;
    clearTimeout(this.monitor);
  }

  private watchSession(misses: number = 0, delay: number = 0): void {
    clearTimeout(this.monitor);
    const generation = ++this.generation;
    if (!hasLocalHost || !this.visible || (this.origin && !this.vpn)) return;
    this.monitor = setTimeout(async () => {
      if (generation !== this.generation) return;
      if (this.busy) {
        this.watchSession(0, 1000);
        return;
      }
      let current = '';
      try {
        current = await vpnPanel(this.directory());
      } catch {}
      if (generation !== this.generation || (this.origin && !this.vpn)) return;
      if (this.busy) {
        this.watchSession(0, 1000);
        return;
      }
      const alive = !!localOrigin(current);
      if (!alive && this.active && misses < 2) {
        this.watchSession(misses + 1, 1500);
        return;
      }
      if (alive) {
        this.interrupted = false;
        this.vpnFailed = false;
      } else if (this.active) {
        this.interrupted = true;
      }
      this.active = alive;
      if (this.vpn && current !== this.link) {
        this.clearPanel();
        return;
      }
      this.watchSession(0, this.vpn ? 2000 : 4000);
    }, delay);
  }

  private checkSetup(): void {
    if (!hasLocalHost) return;
    try {
      this.setup = !hasProfileStore(this.directory());
    } catch {
      this.setup = false;
    }
  }

  private directory(): string {
    return this.getUIContext().getHostContext()!.filesDir + '/service';
  }

  private async openVpn(restart: boolean = false): Promise<void> {
    if (restart && (!this.active || !this.policySaved || this.origin)) return;
    if (this.busy || this.leaving || (this.origin && !this.local)) return;
    if (this.local) {
      this.checkSetup();
      this.missingProfile = this.setup;
      if (this.missingProfile) return;
      await this.disconnect();
      if (this.origin || this.leaving) return;
    }
    this.busy = true;
    this.cancelled = false;
    this.requesting = true;
    this.failed = false;
    this.invalid = false;
    this.vpnFailed = false;
    this.startError = '';
    let requested = '';
    let dir = '';
    try {
      dir = this.getUIContext().getHostContext()!.filesDir;
      const path = this.directory();
      let link = await vpnPanel(path);
      if (!link && this.active) {
        this.active = false;
        this.interrupted = true;
        return;
      }
      if (restart) {
        if (!localOrigin(link) || this.leaving || this.cancelled || !this.visible) return;
        const previous = link;
        await stopVpn();
        this.active = false;
        for (let i = 0; i < 25 && link === previous; i++) {
          if (this.cancelled || this.leaving || !this.visible) return;
          await new Promise<void>((resolve) => { setTimeout(resolve, 200); });
          link = await vpnPanel(path);
        }
        if (link || !this.visible) throw new Error('VPN still active');
      }
      if (!link && !this.leaving && !this.cancelled) {
        const attempt = await callSettings<Attempt>(dir, { action: 'preflight' });
        if (this.leaving || this.cancelled || !this.visible) return;
        this.startError = 'permission';
        await requestVpn(path, attempt.session);
        this.startError = 'timeout';
        requested = attempt.session;
        for (let i = 0; i < 100 && !this.leaving && !this.cancelled && !link; i++) {
          await new Promise<void>((resolve) => { setTimeout(resolve, 300); });
          if (!this.visible && !this.leaving) {
            await new Promise<void>((resolve) => { this.resumeStart = () => resolve(); });
          }
          if (this.leaving || this.cancelled) break;
          link = await vpnPanel(path);
          if (!link && i % 3 === 0) {
            const failure = await callSettings<Startup>(dir, { action: 'failure', session: attempt.session });
            if (failure.reason) {
              this.startError = failure.reason;
              break;
            }
          }
        }
      }
      if (requested && !this.leaving &&
        !(await callSettings<boolean>(dir, { action: 'currentAttempt', session: requested }))) return;
      if (this.leaving) return;
      const origin = localOrigin(link);
      if (!origin || this.cancelled) throw new Error('VPN unavailable');
      if (requested) this.policySaved = false;
      this.active = true;
      this.vpn = true;
      this.link = link;
      this.origin = origin;
      this.interrupted = false;
    } catch (error) {
      if (error.message === 'port_in_use') this.startError = error.message;
      this.interrupted = false;
      this.vpnFailed = !this.cancelled && !this.leaving;
      if (requested) {
        try {
          if (await callSettings<boolean>(dir, { action: 'currentAttempt', session: requested })) await stopVpn();
        } catch {}
      }
    } finally {
      this.requesting = false;
      this.busy = false;
      this.watchSession();
    }
  }

  private failureMessage(): Resource {
    switch (this.startError) {
      case 'port_in_use': return $r('app.string.portBusy');
      case 'permission': return $r('app.string.permissionError');
      case 'timeout': return $r('app.string.startTimeout');
      case 'key': return $r('app.string.vaultError');
      case 'core': return $r('app.string.localError');
      case 'tunnel': return $r('app.string.tunnelError');
      default: return $r('app.string.vpnError');
    }
  }

  private clearPanel(): void {
    clearTimeout(this.monitor);
    this.failed = false;
    this.vpn = false;
    this.missingProfile = false;
    this.checkSetup();
    this.origin = '';
    this.link = '';
    this.invalid = false;
    this.watchSession();
  }

  private async openLocal(): Promise<void> {
    if (this.busy || this.origin || this.active) return;
    this.busy = true;
    this.failed = false;
    this.invalid = false;
    this.vpnFailed = false;
    try {
      const net = await callSettings<NetworkOptions>(this.getUIContext().getHostContext()!.filesDir, { action: 'network' });
      this.localPort = net.port;
      const link = await startLocal(this.directory(), -1, JSON.stringify(net));
      const origin = localOrigin(link);
      if (this.leaving || !origin) {
        await stopLocal(link);
        this.failed = true;
        return;
      }
      this.local = true;
      this.link = link;
      this.origin = origin;
    } catch {
      this.failed = true;
    } finally {
      this.busy = false;
      this.watchSession();
    }
  }

  aboutToDisappear(): void {
    this.leaving = true;
    this.resumeStart?.();
    this.resumeStart = undefined;
    this.onPageHide();
    if (this.local && !this.busy) this.disconnect();
  }

  private async disconnect(stopHomeVpn: boolean = false): Promise<void> {
    if (this.busy) return;
    if (this.local || this.vpn || stopHomeVpn) {
      this.busy = true;
      try {
        if (this.vpn || stopHomeVpn) {
          await stopVpn();
          this.active = false;
          this.interrupted = false;
        } else {
          await stopLocal(this.link);
        }
        this.local = false;
      } catch {
        this.failed = true;
        return;
      } finally {
        this.busy = false;
      }
    }
    this.clearPanel();
  }

  onBackPress(): boolean {
    if (this.requesting) this.cancelled = true;
    if (this.busy) return true;
    if (this.networkEditing) {
      this.networkEditing = false;
      return true;
    }
    if (this.editing) {
      this.cancelPolicy = !this.cancelPolicy;
      return true;
    }
    if (!this.origin && this.remoteExpanded) {
      this.remoteExpanded = false;
      this.invalid = false;
      this.link = '';
      return true;
    }
    if (!this.origin) return false;
    if (this.vpn) {
      this.clearPanel();
    } else {
      this.disconnect();
    }
    return true;
  }

  private resource(request: WebResourceRequest): WebResourceResponse {
    const address = request.getRequestUrl();
    const response = new WebResourceResponse();
    const path = panelPath(this.origin, address);
    if (!path) {
      response.setResponseCode(403);
      response.setReasonMessage('Forbidden');
      response.setResponseData('');
      return response;
    }
    response.setResponseCode(200);
    response.setReasonMessage('OK');
    response.setResponseMimeType(mimeType(path));
    response.setResponseData($rawfile('panel/' + path));
    return response;
  }

  build() {
    Column() {
      if (this.networkEditing) {
        NetworkSettings({ editing: $networkEditing, saved: $policySaved })
      } else if (this.editing) {
        AppPicker({ editing: $editing, saved: $policySaved, cancel: $cancelPolicy })
      } else if (this.origin) {
        Row() {
          Text(this.vpn ? $r('app.string.vpn') : (this.local ? $r('app.string.local') : this.origin)).layoutWeight(1).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
          if (this.local) {
            Button($r('app.string.startVpn')).enabled(!this.busy).onClick(() => { this.openVpn(); })
          }
          Button(this.vpn ? $r('app.string.stopVpn') : (this.local ? $r('app.string.stopLocal') : $r('app.string.disconnect')))
            .enabled(!this.busy).onClick(() => { this.disconnect(); })
        }.padding(12).width('100%')
        if (this.local) {
          Text('HTTP / SOCKS · 127.0.0.1:' + this.localPort.toString()).fontSize(13)
        }
        if (this.missingProfile) {
          Text($r('app.string.importFirst')).fontColor('#B3261E')
        }
        if (this.failed) {
          Text($r('app.string.localError')).fontColor('#B3261E')
        }
        Web({ src: this.link, controller: this.controller, incognitoMode: true })
          .javaScriptAccess(true)
          .domStorageAccess(true)
          .fileAccess(false)
          .onLoadIntercept((event: OnLoadInterceptEvent) => !event.data.getRequestUrl().startsWith(this.origin + '/'))
          .onInterceptRequest((event: OnInterceptRequestEvent) => this.resource(event.request))
          .layoutWeight(1)
          .width('100%')
      } else {
        Scroll() {
          Column({ space: 18 }) {
            Image($r('app.media.icon')).width(74).height(74)
            Text('FunClash').fontSize(32).fontWeight(FontWeight.Bold)
            if (hasLocalHost) {
              if (this.setup && !this.active) {
                Text($r('app.string.vpnInfo')).fontSize(16).lineHeight(25)
                Button(this.busy ? $r('app.string.waiting') : $r('app.string.setupVpn'))
                  .width('100%').height(48).backgroundColor('#864877')
                  .enabled(!this.busy).onClick(() => { this.openLocal(); })
              } else {
                Text(this.active ? $r('app.string.vpnActive') :
                  (this.interrupted ? $r('app.string.vpnEnded') : $r('app.string.vpn'))).fontSize(16).lineHeight(25)
                Button(this.busy ? $r('app.string.waiting') : (this.active ? $r('app.string.viewVpn') :
                  (this.interrupted ? $r('app.string.reconnect') : $r('app.string.startVpn'))))
                  .width('100%').height(48).backgroundColor('#864877')
                  .enabled(!this.busy).onClick(() => { this.openVpn(); })
              }
              if (this.active) {
                if (this.visible && !this.busy) {
                  Dashboard()
                }
                Button($r('app.string.stopVpn')).enabled(!this.busy).onClick(() => { this.disconnect(true); })
              }
              if (this.requesting) {
                Button($r('app.string.cancelVpn')).onClick(() => { this.cancelled = true; })
              }
              if (this.vpnFailed) {
                Text(this.failureMessage()).fontColor('#B3261E')
              }
              Button($r('app.string.networkSettings')).enabled(!this.busy)
                .onClick(() => { this.networkEditing = true; })
              Button($r('app.string.appPolicy')).enabled(!this.busy).onClick(() => {
                this.cancelPolicy = false;
                this.editing = true;
              })
              if (this.policySaved) {
                Text($r('app.string.savedApps')).fontSize(14)
                if (this.active && !this.busy) {
                  Text($r('app.string.restartNotice')).fontSize(14)
                  Button($r('app.string.applyVpn')).onClick(() => { this.openVpn(true); })
                }
              }
              if (!this.setup && !this.active) {
                Divider()
                Text($r('app.string.local')).fontSize(22).fontWeight(FontWeight.Medium)
                Text($r('app.string.localInfo')).fontSize(16).lineHeight(25)
                Button($r('app.string.openLocal')).width('100%').height(48).backgroundColor('#864877')
                  .enabled(!this.busy).onClick(() => { this.openLocal(); })
              }
              if (this.failed) {
                Text($r('app.string.localError')).fontColor('#B3261E')
              }
              Divider()
            }
            if (hasLocalHost) {
              Button(this.remoteExpanded ? $r('app.string.hideRemote') : $r('app.string.remote'))
                .enabled(!this.busy).onClick(() => {
                  this.remoteExpanded = !this.remoteExpanded;
                  this.invalid = false;
                  this.link = '';
                })
            } else {
              Text($r('app.string.remote')).fontSize(22).fontWeight(FontWeight.Medium)
            }
            if (!hasLocalHost || this.remoteExpanded) {
              Text($r('app.string.instructions')).fontSize(16).lineHeight(25)
              TextInput({ text: this.link, placeholder: $r('app.string.address') })
                .type(InputType.Password)
                .showPasswordIcon(false)
                .maxLength(2048)
                .onChange((value: string) => {
                  this.link = value.trim();
                  this.invalid = false;
                })
              if (this.invalid) {
                Text($r('app.string.invalid')).fontColor('#B3261E')
              }
              Button($r('app.string.connect')).width('100%').height(48).backgroundColor('#864877')
                .enabled(!this.busy && this.link.length > 0)
                .onClick(() => {
                  this.failed = false;
                  const origin = panelOrigin(this.link);
                  if (origin) this.link = origin + '/' + this.link.substring(this.link.indexOf('#'));
                  this.origin = origin;
                  this.invalid = this.origin.length === 0;
                })
            }
          }.width('100%').constraintSize({ maxWidth: 520 }).padding(28)
        }.layoutWeight(1)
      }
    }.width('100%').height('100%')
  }
}
