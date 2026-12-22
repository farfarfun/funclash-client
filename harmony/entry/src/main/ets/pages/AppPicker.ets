import { AppChoice, catalog, matching } from './AppCatalog';
import { callSettings, Policy, Selection } from './PolicyStore';

@Component
export struct AppPicker {
  @Link editing: boolean;
  @Link saved: boolean;
  @Link cancel: boolean;
  @State busy: boolean = true;
  @State bypassLimit: number = 0;
  @State appLimit: number = 0;
  @State mode: string = 'all';
  @State allowed: string[] = [];
  @State bypassed: string[] = [];
  @State query: string = '';
  @State selectedOnly: boolean = false;
  @State rows: AppChoice[] = [];
  @State error: boolean = false;
  @State unavailable: boolean = false;
  @State manual: boolean = false;
  @State input: string = '';
  private choices: AppChoice[] = [];

  aboutToAppear(): void {
    this.load();
  }

  private async load(): Promise<void> {
    try {
      const policy = await callSettings<Policy>(this.getUIContext().getHostContext()!.filesDir, { action: 'read' });
      this.appLimit = policy.limit;
      this.bypassLimit = policy.bypassLimit;
      this.mode = policy.mode;
      this.allowed = policy.allow;
      this.bypassed = policy.bypass;
      this.choices = catalog(this.allowed.concat(this.bypassed));
      this.filter();
    } catch {
      this.unavailable = true;
    } finally {
      this.busy = false;
    }
  }

  private selected(): string[] {
    return this.mode === 'only' ? this.allowed : this.bypassed;
  }

  private limit(): number {
    return this.mode === 'only' ? this.appLimit : this.bypassLimit;
  }

  private filter(): void {
    this.rows = matching(this.choices, this.query, this.selected(), this.selectedOnly);
  }

  private changeMode(mode: string): void {
    if (this.mode === mode) return;
    this.mode = mode;
    this.query = '';
    this.selectedOnly = false;
    this.error = false;
    this.filter();
  }

  private async change(ids: string[], add: boolean): Promise<void> {
    if (this.busy) return;
    this.busy = true;
    try {
      const reply = await callSettings<Selection>(this.getUIContext().getHostContext()!.filesDir, {
        action: 'select', mode: this.mode, input: ids.join('\n'), add: add, selected: this.selected().join('\n')
      });
      const names = reply.names;
      if (this.mode === 'only') this.allowed = names;
      else this.bypassed = names;
      this.error = false;
      if (this.selectedOnly) this.filter();
    } catch {
      this.error = true;
    } finally {
      this.busy = false;
    }
  }

  private async addInput(): Promise<void> {
    try {
      await this.change([this.input], true);
      if (this.error) return;
      this.choices = catalog(this.allowed.concat(this.bypassed));
      this.manual = false;
      this.input = '';
      this.query = '';
      this.selectedOnly = true;
      this.filter();
    } catch {
      this.error = true;
    }
  }

  private async save(): Promise<void> {
    if (this.busy) return;
    this.busy = true;
    try {
      await callSettings<Object>(this.getUIContext().getHostContext()!.filesDir, {
        action: 'savePolicy', policy: {
          mode: this.mode, allow: this.allowed.join('\n'), bypass: this.bypassed.join('\n')
        }
      });
      this.saved = true;
      this.editing = false;
    } catch {
      this.error = true;
    } finally {
      this.busy = false;
    }
  }

  @Builder
  option(value: string, label: Resource) {
    Row() {
      Text(label).layoutWeight(1)
      Radio({ value: value, group: 'vpnPolicy' }).checked(this.mode === value)
        .onChange((checked: boolean) => { if (checked) this.changeMode(value); })
    }.width('100%').onClick(() => { this.changeMode(value); })
  }

  @Builder
  directory() {
    Text($r('app.string.catalogHint')).fontSize(13)
    Search({ value: this.query, placeholder: $r('app.string.searchApps') })
      .onChange((text: string) => { this.query = text; this.filter(); })
    Row({ space: 10 }) {
      Text(this.selected().length.toString() + ' / ' + this.limit().toString()).layoutWeight(1)
      Button(this.selectedOnly ? $r('app.string.showAll') : $r('app.string.showSelected'))
        .onClick(() => { this.selectedOnly = !this.selectedOnly; this.filter(); })
      Button($r('app.string.addApps')).onClick(() => { this.manual = true; this.error = false; })
    }.width('100%')
    if (this.rows.length === 0) {
      Text($r('app.string.noApps')).layoutWeight(1)
    } else {
      Row({ space: 12 }) {
        Button($r('app.string.selectVisible')).onClick(() => {
          this.change(this.rows.map((item: AppChoice) => item.id), true);
        })
        Button($r('app.string.clearVisible')).onClick(() => {
          this.change(this.rows.map((item: AppChoice) => item.id), false);
        })
      }
      List({ space: 6 }) {
        ForEach(this.rows, (item: AppChoice) => {
          ListItem() {
            Row({ space: 8 }) {
              Column({ space: 3 }) {
                Text(item.title || item.id).fontSize(16)
                if (item.title) {
                  Text(item.id).fontSize(12)
                }
              }.alignItems(HorizontalAlign.Start).layoutWeight(1)
                .onClick(() => { this.change([item.id], !this.selected().includes(item.id)); })
              Checkbox({ name: item.id }).select(this.selected().includes(item.id))
                .enabled(this.selected().includes(item.id) || this.selected().length < this.limit())
                .accessibilityText(item.title || item.id)
                .onChange((checked: boolean) => { this.change([item.id], checked); })
            }.width('100%').padding(6)
          }
        }, (item: AppChoice) => item.id)
      }.layoutWeight(1).width('100%')
    }
  }

  build() {
    Column({ space: 10 }) {
      Text($r('app.string.appPolicy')).fontSize(22).fontWeight(FontWeight.Bold)
      if (this.unavailable) {
        Text($r('app.string.policyError')).layoutWeight(1)
        Button($r('app.string.cancelEdit')).onClick(() => { this.editing = false; })
      } else if (this.cancel) {
        Text($r('app.string.discardPrompt')).layoutWeight(1)
        Button($r('app.string.keepEditing')).onClick(() => { this.cancel = false; })
        Button($r('app.string.discard')).onClick(() => { this.editing = false; })
      } else {
        if (this.manual) {
          Text($r('app.string.policyHint'))
          TextArea({ text: this.input, placeholder: 'com.example.app' })
            .layoutWeight(1).maxLength(this.limit() * 129)
            .onChange((value: string) => { this.input = value; })
        } else {
          this.option('all', $r('app.string.allApps'))
          this.option('only', $r('app.string.onlyApps'))
          this.option('bypass', $r('app.string.skipApps'))
          if (this.mode === 'all') {
            Text($r('app.string.allAppsHint')).layoutWeight(1)
          } else {
            this.directory()
          }
        }
        if (this.error) {
          Text($r('app.string.policyError')).fontColor('#B3261E').fontSize(14)
        }
        Row({ space: 12 }) {
          Button($r('app.string.cancelEdit')).onClick(() => {
            if (this.manual) {
              this.manual = false;
              this.input = '';
              this.error = false;
            } else {
              this.cancel = true;
            }
          })
          Button(this.manual ? $r('app.string.addApps') : $r('app.string.saveApps'))
            .backgroundColor('#864877').onClick(() => {
              if (this.manual) this.addInput();
              else this.save();
            })
        }
      }
    }.enabled(!this.busy).padding(16).width('100%').height('100%').constraintSize({ maxWidth: 560 })
  }
}
