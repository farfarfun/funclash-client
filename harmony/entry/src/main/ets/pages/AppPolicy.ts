export const ownBundle = 'com.farfarfun.funclash';

interface Lists {
  mode: string;
  allow: string;
  bypass: string;
}

export function bundles(text: string, limit: number): string[] {
  const names = new Set<string>();
  for (const line of text.split('\n')) {
    const name = line.trim();
    if (!name) continue;
    if (name === ownBundle || name.length > 128 || !/^[a-zA-Z][a-zA-Z0-9_]*(\.[a-zA-Z0-9_]+)+$/.test(name)) {
      throw new Error('Invalid bundle');
    }
    names.add(name);
  }
  if (names.size > limit) throw new Error('Too many applications');
  return Array.from(names);
}

export class AppPolicy {
  mode: string;
  allow: string[];
  bypass: string[];

  constructor(mode: string, allow: string, bypass: string, limit: number) {
    if (mode !== 'all' && mode !== 'only' && mode !== 'bypass') throw new Error('Invalid policy');
    this.mode = mode;
    this.allow = bundles(allow, limit);
    this.bypass = bundles(bypass, limit - 1);
    if (mode === 'only' && !this.allow.length) throw new Error('Empty allowlist');
  }

  static decode(text: string, limit: number): AppPolicy {
    if (text.startsWith('{')) {
      const lists = JSON.parse(text) as Lists;
      return new AppPolicy(lists.mode, lists.allow, lists.bypass, limit);
    }
    const lines = text.split('\n');
    const mode = lines.shift();
    if (mode !== 'only' && mode !== 'bypass') throw new Error('Invalid legacy policy');
    const names = lines.join('\n');
    return new AppPolicy(mode, mode === 'only' ? names : '', mode === 'bypass' ? names : '', limit);
  }

  encode(): string {
    const lists: Lists = { mode: this.mode, allow: this.allow.join('\n'), bypass: this.bypass.join('\n') };
    return JSON.stringify(lists);
  }
}
