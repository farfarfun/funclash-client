import { fileIo } from '@kit.CoreFileKit';
import { deviceInfo } from '@kit.BasicServicesKit';
import { AppPolicy } from './AppPolicy';

export const appLimit: number = deviceInfo.sdkApiVersion >= 23 ? 256 : 64;

export function readPolicy(dir: string): AppPolicy {
  const path = dir + '/vpn-apps';
  return fileIo.accessSync(path) ? AppPolicy.decode(fileIo.readTextSync(path), appLimit) :
    new AppPolicy('all', '', '', appLimit);
}

export function writePolicy(dir: string, policy: AppPolicy): void {
  const path = dir + '/vpn-apps';
  const temp = path + '.tmp';
  const file = fileIo.openSync(temp, fileIo.OpenMode.CREATE | fileIo.OpenMode.WRITE_ONLY | fileIo.OpenMode.TRUNC);
  try {
    const text = policy.encode();
    if (fileIo.writeSync(file.fd, text) !== text.length) throw new Error('Incomplete policy');
  } finally {
    fileIo.closeSync(file);
  }
  fileIo.renameSync(temp, path);
}
