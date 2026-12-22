import { webview } from '@kit.ArkWeb';
import { url } from '@kit.ArkTS';

function panelOrigin(link: string): string {
  if (!/^https:\/\/[a-zA-Z0-9.\-\[\]:]+\/?#token=[a-zA-Z0-9_-]+$/.test(link)) {
    return '';
  }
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

  private disconnect(): void {
    this.origin = '';
    this.link = '';
    this.invalid = false;
  }

  onBackPress(): boolean {
    if (!this.origin) return false;
    this.disconnect();
    return true;
  }

  private resource(request: WebResourceRequest): WebResourceResponse {
    const address = request.getRequestUrl();
    const response = new WebResourceResponse();
    const relative = address.substring(this.origin.length + 1).split(/[?#]/)[0];
    let path = 'index.html';
    try {
      if (relative.length > 0) path = decodeURIComponent(relative);
    } catch {
      path = '';
    }
    if (!path || !address.startsWith(this.origin + '/') || path.includes('..') ||
      path.startsWith('/') || path.includes('\\') || path.includes('\u0000')) {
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
      if (this.origin) {
        Row() {
          Text(this.origin).layoutWeight(1).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
          Button($r('app.string.disconnect')).onClick(() => this.disconnect())
        }.padding(12).width('100%')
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
              .enabled(this.link.length > 0)
              .onClick(() => {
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
