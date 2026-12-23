export const hasLocalHost: boolean = false;

export async function startLocal(path: string, fd: number, network: string): Promise<string> {
  throw new Error('Remote panel only');
}

export async function stopLocal(link: string): Promise<void> {}

export async function vpnPanel(path: string): Promise<string> { return ''; }
export function hasProfileStore(path: string): boolean { return false; }
export async function requestVpn(path: string, session: string): Promise<void> { throw new Error('Remote panel only'); }
export async function stopVpn(): Promise<void> {}

export async function settings(dir: string, request: string): Promise<string> {
  throw new Error('Remote panel only');
}
