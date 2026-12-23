import { deviceInfo } from '@kit.BasicServicesKit';
import { fileIo } from '@kit.CoreFileKit';
import { asset } from '@kit.AssetStoreKit';
import { cryptoFramework } from '@kit.CryptoArchitectureKit';
import { taskpool, util } from '@kit.ArkTS';
import { vpnExtension } from '@kit.NetworkKit';
import { Want } from '@kit.AbilityKit';
import host from 'libfunclash.so';

export const hasLocalHost: boolean = true;

async function vaultKey(path: string): Promise<Uint8Array> {
  const alias = new util.TextEncoder().encodeInto('funclash.profile.v1');
  const query: asset.AssetMap = new Map();
  query.set(asset.Tag.ALIAS, alias);
  query.set(asset.Tag.RETURN_TYPE, asset.ReturnType.ALL);
  try {
    const rows = await asset.query(query);
    const key = rows[0].get(asset.Tag.SECRET) as Uint8Array;
    if (key.length !== 32) throw new Error('Invalid key');
    return key;
  } catch (error) {
    if (error.code !== asset.ErrorCode.NOT_FOUND || fileIo.accessSync(path + '/profiles.enc')) {
      throw new Error('Profile key unavailable');
    }
  }
  const key = (await cryptoFramework.createRandom().generateRandom(32)).data;
  const entry: asset.AssetMap = new Map();
  entry.set(asset.Tag.ALIAS, alias);
  entry.set(asset.Tag.SECRET, key);
  entry.set(asset.Tag.ACCESSIBILITY, asset.Accessibility.DEVICE_UNLOCKED);
  await asset.add(entry);
  return key;
}

@Concurrent
function startWorker(path: string, key: Uint8Array, fd: number, network: string): string {
  try {
    return host.open(path, key, fd, network);
  } finally {
    key.fill(0);
  }
}

@Concurrent
function stopWorker(link: string): void {
  host.close(link);
}

export async function startLocal(path: string, fd: number, network: string): Promise<string> {
  const key = await vaultKey(path);
  try {
    return await taskpool.execute(startWorker, path, key, fd, network) as string;
  } finally {
    key.fill(0);
  }
}

export async function stopLocal(link: string): Promise<void> {
  await taskpool.execute(stopWorker, link);
}

export const vpnWant: Want = {
  bundleName: 'com.farfarfun.funclash',
  abilityName: 'FunClashVpn'
};

@Concurrent
function readPanel(path: string): string {
  return host.vpnPanel(path);
}

export async function vpnPanel(path: string): Promise<string> {
  return await taskpool.execute(readPanel, path) as string;
}

export function hasProfileStore(path: string): boolean {
  return fileIo.accessSync(path + '/profiles.enc');
}

export async function requestVpn(path: string, session: string): Promise<void> {
  if (!hasProfileStore(path)) throw new Error('Missing profile');
  const want: Want = { bundleName: vpnWant.bundleName, abilityName: vpnWant.abilityName, parameters: { session: session } };
  await vpnExtension.startVpnExtensionAbility(want);
}

export async function stopVpn(): Promise<void> {
  await vpnExtension.stopVpnExtensionAbility(vpnWant);
}

@Concurrent
function settingsWorker(dir: string, api: number, request: string): string {
  return host.settings(dir, api, request);
}

export async function settings(dir: string, request: string): Promise<string> {
  return await taskpool.execute(settingsWorker, dir, deviceInfo.sdkApiVersion, request) as string;
}
