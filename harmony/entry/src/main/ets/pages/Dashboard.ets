import { callSettings } from './PolicyStore';

interface Summary {
  session: string;
  profile: string;
  mode: string;
  group: string;
  node: string;
  uptime: string;
  up: number;
  down: number;
  count: number;
}

interface Row {
  id: string;
  host: string;
  port: number;
  type: string;
  start: string;
  route: string;
  rule: string;
  rulePayload: string;
}

interface EventRow {
  time: number;
  level: string;
  category: string;
}

interface Details {
  rows?: Row[];
  events?: EventRow[];
}

interface Report {
  port: boolean;
  dns: boolean;
  delay?: number;
}

function volume(bytes: number): string {
  return (bytes / 1048576).toFixed(2) + ' MiB';
}

@Component
export struct Dashboard {
  @State info?: Summary = undefined;
  @State rows: Row[] = [];
  @State events: EventRow[] = [];
  @State tab: string = '';
  @State report: string = '';
  @State confirmAll: boolean = false;
  @State waiting: boolean = false;
  @State failed: boolean = false;
  private timer: number = -1;
  private generation: number = 0;

  aboutToAppear(): void {
    this.refresh();
  }

  aboutToDisappear(): void {
    this.generation++;
    clearTimeout(this.timer);
  }

  private dir(): string {
    return this.getUIContext().getHostContext()!.filesDir;
  }

  private async refresh(): Promise<void> {
    clearTimeout(this.timer);
    const generation = ++this.generation;
    try {
      const info = await callSettings<Summary>(this.dir(), { action: 'summary' });
      if (generation !== this.generation) return;
      if (info.session !== this.info?.session) {
        this.confirmAll = false;
        this.report = '';
        this.rows = [];
        this.events = [];
      }
      this.info = info;
      if (this.tab) {
        const details = await callSettings<Details>(this.dir(), { action: this.tab, session: info.session });
        if (generation !== this.generation) return;
        this.rows = details.rows ?? [];
        this.events = details.events ?? [];
      }
      this.failed = false;
    } catch {
      if (generation === this.generation) {
        this.failed = true;
        this.info = undefined;
        this.rows = [];
        this.events = [];
        this.confirmAll = false;
      }
    } finally {
      if (generation === this.generation) {
        this.timer = setTimeout(() => { this.refresh(); }, this.tab ? 2000 : 4000);
      }
    }
  }

  private show(tab: string): void {
    if (this.waiting) return;
    this.confirmAll = false;
    this.tab = this.tab === tab ? '' : tab;
    this.refresh();
  }

  private async run(action: string, id: string = ''): Promise<void> {
    if (!this.info || this.waiting) return;
    const session = this.info.session;
    clearTimeout(this.timer);
    const generation = ++this.generation;
    this.waiting = true;
    this.confirmAll = false;
    this.report = '';
    try {
      const result = await callSettings<Report>(this.dir(), { action: action, id: id, session: session });
      if (generation !== this.generation) return;
      if (action === 'diagnose') {
        const delay = result.delay ? result.delay.toString() + ' ms' : (result.delay === 0 ? '✗' : '—');
        this.report = 'TCP ' + (result.port ? '✓' : '✗') + '   DNS ' + (result.dns ? '✓' : '✗') + '   HTTPS ' + delay;
      }
    } catch {
      if (generation === this.generation) this.failed = true;
    } finally {
      if (generation === this.generation) {
        this.waiting = false;
        this.refresh();
      }
    }
  }

  build() {
    Column({ space: 10 }) {
      if (this.info) {
        Text(this.info.profile + ' · ' + this.info.mode).fontWeight(FontWeight.Medium).maxLines(2)
        if (this.info.node) {
          Text(this.info.group + ' → ' + this.info.node).maxLines(2)
        }
        Text(this.info.uptime + '   ↑ ' + volume(this.info.up) + '   ↓ ' + volume(this.info.down)).fontSize(14)
        Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.Center }) {
          Button($r('app.string.liveRows', this.info.count)).onClick(() => { this.show('connections'); })
          Button($r('app.string.runLogs')).onClick(() => { this.show('logs'); })
          Button($r('app.string.diagnose')).onClick(() => { this.run('diagnose'); })
        }.enabled(!this.waiting)
        Text($r('app.string.probeHint')).fontSize(12)
        if (this.waiting) {
          Text($r('app.string.waiting'))
        }
        if (this.report) {
          Text(this.report).copyOption(CopyOptions.LocalDevice)
        }
        if (this.tab === 'connections') {
          if (this.rows.length > 0) {
            Button(this.confirmAll ? $r('app.string.confirmClose') : $r('app.string.closeAll'))
              .enabled(!this.waiting).onClick(() => {
                if (this.confirmAll) this.run('closeAll');
                else this.confirmAll = true;
              })
            if (this.confirmAll) {
              Button($r('app.string.cancelEdit')).onClick(() => { this.confirmAll = false; })
            }
          }
          ForEach(this.rows, (row: Row) => {
            Column({ space: 4 }) {
              Text(row.type + '  ' + row.host + ':' + row.port).maxLines(2)
              Text((row.route || '—') + ' · ' + (row.rule || '') + ' ' + (row.rulePayload || '')).fontSize(14)
              Text(row.start || '—').fontSize(12)
              Button($r('app.string.closeRow')).enabled(!this.waiting)
                .onClick(() => { this.run('close', row.id); })
            }
          }, (row: Row) => row.id)
        } else if (this.tab === 'logs') {
          ForEach(this.events, (item: EventRow) => {
            Text(new Date(item.time).toLocaleTimeString() + '  ' + item.level + ' · ' + item.category).fontSize(14)
          })
        }
        if ((this.tab === 'logs' && !this.events.length) || (this.tab === 'connections' && !this.rows.length)) {
          Text($r('app.string.emptyEvents'))
        }
      }
      if (this.failed) {
        Text($r('app.string.refreshFailed')).fontColor('#B3261E')
      }
    }.width('100%')
  }
}
