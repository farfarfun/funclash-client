export const hasLocalHost: boolean = false;

export async function startLocal(path: string): Promise<string> {
  throw new Error('Remote panel only');
}

export async function stopLocal(): Promise<void> {}
