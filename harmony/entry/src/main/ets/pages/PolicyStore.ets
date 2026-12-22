import { vpnExtension } from '@kit.NetworkKit';
import { settings } from './LocalHost';

export interface NetworkOptions {
  port: number;
  mtu: number;
  ipv6: boolean;
  dnsHijack: boolean;
}

export interface VpnPlan {
  network: NetworkOptions;
  vpn: vpnExtension.VpnConfig;
}

export interface Policy {
  mode: string;
  allow: string[];
  bypass: string[];
  limit: number;
  bypassLimit: number;
}

export interface Selection {
  names: string[];
}

interface PolicyInput {
  mode: string;
  allow: string;
  bypass: string;
}

export interface Attempt {
  session: string;
}

export interface Startup {
  reason?: string;
}

interface Command {
  session?: string;
  id?: string;
  reason?: string;
  action: string;
  policy?: PolicyInput;
  network?: NetworkOptions;
  port?: number;
  mode?: string;
  selected?: string;
  input?: string;
  add?: boolean;
}

interface Failure {
  error?: string;
}

export async function callSettings<T>(dir: string, request: Command): Promise<T> {
  const reply = await settings(dir, JSON.stringify(request));
  const value = JSON.parse(reply) as Failure;
  if (value.error) throw new Error(value.error);
  return value as T;
}
