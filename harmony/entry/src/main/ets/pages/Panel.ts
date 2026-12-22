export function isPairingLink(link: string): boolean {
  return /^https:\/\/[a-zA-Z0-9.\-\[\]:]+\/?#token=[a-zA-Z0-9_-]+$/.test(link);
}

export function panelPath(origin: string, address: string): string {
  if (!origin || !address.startsWith(origin + '/')) return '';
  const relative = address.substring(origin.length + 1).split(/[?#]/)[0];
  if (!relative) return 'index.html';
  try {
    const path = decodeURIComponent(relative);
    if (path.includes('..') || path.startsWith('/') || path.includes('\\') || path.includes('\u0000')) return '';
    return path;
  } catch {
    return '';
  }
}
