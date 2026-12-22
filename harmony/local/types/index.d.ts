export const settings: (dir: string, api: number, request: string) => string;
export const open: (path: string, key: Uint8Array, fd: number, network: string) => string;
export const close: () => void;
export const vpnPanel: (path: string) => string;
export const networkChanged: () => void;
export const alive: () => boolean;
