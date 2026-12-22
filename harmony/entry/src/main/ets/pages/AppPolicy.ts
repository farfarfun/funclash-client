export const ownBundle = 'com.farfarfun.funclash';

export class AppPolicy {
  only: boolean = false;
  names: string[] = [];

  constructor(text: string, limit: number) {
    const lines = text.split('\n');
    const mode = lines.shift();
    if (mode !== 'only' && mode !== 'bypass') throw new Error('Invalid policy');
    this.only = mode === 'only';
    const names = new Set<string>();
    for (const line of lines) {
      const name = line.trim();
      if (!name) continue;
      if (name === ownBundle || name.length > 128 || !/^[a-zA-Z][a-zA-Z0-9_]*(\.[a-zA-Z0-9_]+)+$/.test(name)) {
        throw new Error('Invalid bundle');
      }
      names.add(name);
    }
    if ((this.only && !names.size) || names.size > limit - (this.only ? 0 : 1)) {
      throw new Error('Invalid application count');
    }
    this.names = Array.from(names);
  }

  encode(): string {
    return (this.only ? 'only\n' : 'bypass\n') + this.names.join('\n');
  }
}
