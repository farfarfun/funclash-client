import { AppPolicy } from './AppPolicy';
import { appLimit, readPolicy, writePolicy } from './PolicyStore';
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
  @State editing: boolean = false;
  @State policyMode: string = 'all';
  @State allowedApps: string = '';
  @State bypassedApps: string = '';
  @State policySaved: boolean = false;
  @State policyError: boolean = false;
  @State interrupted: boolean = false;
  private visible: boolean = false;
  private generation: number = 0;

  onPageShow(): void {
    this.leaving = false;
    this.visible = true;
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

  private editPolicy(): void {
    this.policyError = false;
    this.policySaved = false;
    this.editing = !this.editing;
    if (!this.editing) return;
    try {
      const policy = readPolicy(this.getUIContext().getHostContext()!.filesDir);
      this.policyMode = policy.mode;
      this.allowedApps = policy.allow.join('\n');
      this.bypassedApps = policy.bypass.join('\n');
    } catch {
      this.policyError = true;
    }
  }

  private savePolicy(): void {
    try {
      const policy = new AppPolicy(this.policyMode, this.allowedApps, this.bypassedApps, appLimit);
      writePolicy(this.getUIContext().getHostContext()!.filesDir, policy);
      this.editing = false;
      this.policySaved = true;
      this.policyError = false;
    } catch {
      this.policyError = true;
    }
  }

  private directory(): string {
    return this.getUIContext().getHostContext()!.filesDir + '/service';
  }

  private async openVpn(): Promise<void> {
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
    let requested = false;
    try {
      const path = this.directory();
      let link = await vpnPanel(path);
      if (!link && this.active) {
        this.active = false;
        this.interrupted = true;
        return;
      }
      if (!link && !this.leaving && !this.cancelled) {
        await requestVpn(path);
        requested = true;
        for (let i = 0; i < 100 && !this.leaving && !this.cancelled && !link; i++) {
          await new Promise<void>((resolve) => { setTimeout(resolve, 300); });
          link = await vpnPanel(path);
        }
      }
      const origin = localOrigin(link);
      if (!origin || this.leaving || this.cancelled) throw new Error('VPN unavailable');
      if (requested) this.policySaved = false;
      this.active = true;
      this.vpn = true;
      this.link = link;
      this.origin = origin;
      this.interrupted = false;
    } catch {
      this.interrupted = false;
      this.vpnFailed = !this.cancelled;
      if (requested) {
        try {
          await stopVpn();
        } catch {}
      }
    } finally {
      this.requesting = false;
      this.busy = false;
      this.watchSession();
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
      const link = await startLocal(this.directory());
      const origin = localOrigin(link);
      if (this.leaving || !origin) {
        await stopLocal();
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
          await stopLocal();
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
    if (!this.origin && this.editing) {
      this.editing = false;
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

  @Builder
  policyOption(mode: string, label: Resource) {
    Row() {
      Text(label).layoutWeight(1)
      Radio({ value: mode, group: 'vpnPolicy' }).checked(this.policyMode === mode)
        .onChange((checked: boolean) => { if (checked) this.policyMode = mode; })
    }.width('100%').onClick(() => { this.policyMode = mode; })
  }

  build() {
    Column() {
      if (this.origin) {
        Row() {
          Text(this.vpn ? $r('app.string.vpn') : (this.local ? $r('app.string.local') : this.origin)).layoutWeight(1).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
          if (this.local) {
            Button($r('app.string.startVpn')).enabled(!this.busy).onClick(() => { this.openVpn(); })
          }
          Button(this.vpn ? $r('app.string.stopVpn') : (this.local ? $r('app.string.stopLocal') : $r('app.string.disconnect')))
            .enabled(!this.busy).onClick(() => { this.disconnect(); })
        }.padding(12).width('100%')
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
                  .enabled(!this.busy && !this.editing).onClick(() => { this.openLocal(); })
              } else {
                Text(this.active ? $r('app.string.vpnActive') :
                  (this.interrupted ? $r('app.string.vpnEnded') : $r('app.string.vpn'))).fontSize(16).lineHeight(25)
                Button(this.busy ? $r('app.string.waiting') : (this.active ? $r('app.string.viewVpn') :
                  (this.interrupted ? $r('app.string.reconnect') : $r('app.string.startVpn'))))
                  .width('100%').height(48).backgroundColor('#864877')
                  .enabled(!this.busy && !this.editing).onClick(() => { this.openVpn(); })
              }
              if (this.active) {
                Button($r('app.string.stopVpn')).enabled(!this.busy).onClick(() => { this.disconnect(true); })
              }
              if (this.requesting) {
                Button($r('app.string.cancelVpn')).onClick(() => { this.cancelled = true; })
              }
              if (this.vpnFailed) {
                Text($r('app.string.vpnError')).fontColor('#B3261E')
              }
              Button(this.editing ? $r('app.string.cancelEdit') : $r('app.string.appPolicy'))
                .enabled(!this.busy).onClick(() => { this.editPolicy(); })
              if (this.policySaved) {
                Text($r('app.string.savedApps')).fontSize(14)
              }
              if (this.editing) {
                Text($r('app.string.policyHint')).fontSize(14)
                this.policyOption('all', $r('app.string.allApps'))
                this.policyOption('only', $r('app.string.onlyApps'))
                this.policyOption('bypass', $r('app.string.skipApps'))
                if (this.policyMode === 'only') {
                  TextArea({ text: this.allowedApps, placeholder: 'com.example.app' })
                    .height(120).maxLength(appLimit * 129)
                    .onChange((value: string) => { this.allowedApps = value; })
                } else if (this.policyMode === 'bypass') {
                  TextArea({ text: this.bypassedApps, placeholder: 'com.example.app' })
                    .height(120).maxLength((appLimit - 1) * 129)
                    .onChange((value: string) => { this.bypassedApps = value; })
                }
                if (this.policyError) {
                  Text($r('app.string.policyError')).fontColor('#B3261E')
                }
                Button($r('app.string.saveApps')).enabled(!this.busy).onClick(() => { this.savePolicy(); })
              }
              if (!this.setup && !this.active) {
                Divider()
                Text($r('app.string.local')).fontSize(22).fontWeight(FontWeight.Medium)
                Text($r('app.string.localInfo')).fontSize(16).lineHeight(25)
                Button($r('app.string.openLocal')).width('100%').height(48).backgroundColor('#864877')
                  .enabled(!this.busy && !this.editing).onClick(() => { this.openLocal(); })
              }
              if (this.failed) {
                Text($r('app.string.localError')).fontColor('#B3261E')
              }
              Divider()
            }
            Text($r('app.string.remote')).fontSize(22).fontWeight(FontWeight.Medium)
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
              .enabled(!this.busy && !this.editing && this.link.length > 0)
              .onClick(() => {
                this.failed = false;
                const origin = panelOrigin(this.link);
                if (origin) this.link = origin + '/' + this.link.substring(this.link.indexOf('#'));
                this.origin = origin;
                this.invalid = this.origin.length === 0;
              })
          }.width('100%').constraintSize({ maxWidth: 520 }).padding(28)
        }.layoutWeight(1)
      }
    }.width('100%').height('100%')
  }
}
