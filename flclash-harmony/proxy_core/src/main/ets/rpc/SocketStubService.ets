import { socket } from '@kit.NetworkKit';
import { common } from '@kit.AbilityKit';
import { CommonVpnService } from './CommonVpnService';
import { FlClashVpnService } from './FlClashVpnService';
import { RpcRequest } from './RpcRequest';
import { fileIo } from '@kit.CoreFileKit';
import { util } from '@kit.ArkTS';
import { BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { writeFile } from '../fileUtils';

const DOMAIN: number = 0x0000;
const TAG: string = 'FlClash.Stub';

function formatBusinessError(e: Object): string {
  const bErr = e as BusinessError;
  if (bErr && bErr.code !== undefined) {
    return `code=${bErr.code} msg=${bErr.message ?? ''}`;
  }
  if (e instanceof Error) {
    return e.message;
  }
  try {
    return JSON.stringify(e);
  } catch (_) {
    return String(e);
  }
}

export class SocketStubService {
  tcpServer: socket.TCPSocketServer = socket.constructTCPSocketServerInstance();
  clientPool: Map<number, socket.TCPSocketConnection> = new Map();
  clientBuffers: Map<number, string> = new Map();
  clientDecoders: Map<number, util.TextDecoder> = new Map();
  vpnService: CommonVpnService;
  private textEncoder: util.TextEncoder = new util.TextEncoder();

  constructor(context: common.Context) {
    this.vpnService = new FlClashVpnService(context);
  }

  async startService(requestId: number): Promise<void> {
    const portPath = this.vpnService.context.filesDir + '/vpn_ipc_port.txt';
    try {
      await this.vpnService.init();
      try {
        if (await fileIo.access(portPath)) {
          await fileIo.unlink(portPath);
        }
      } catch (e) {
        hilog.warn(DOMAIN, TAG, 'clean stale port file failed: %{public}s', formatBusinessError(e as Object));
      }

      await this.tcpServer.listen({ address: '127.0.0.1', port: 0, family: 1 });
      const localAddr = await this.tcpServer.getLocalAddress();
      const port = localAddr.port ?? 0;
      if (port <= 0) {
        throw new Error(`invalid bound TCP port: ${port}`);
      }

      this.tcpServer.on('connect', (client: socket.TCPSocketConnection) => {
        this.clientPool.set(client.clientId, client);
        this.clientBuffers.set(client.clientId, '');
        this.clientDecoders.set(client.clientId, util.TextDecoder.create('utf-8'));

        client.on('message', (value: socket.SocketMessageInfo) => {
          const decoder = this.clientDecoders.get(client.clientId) ?? util.TextDecoder.create('utf-8');
          const chunk = decoder.decodeToString(new Uint8Array(value.message), { stream: true });
          const nextBuf = (this.clientBuffers.get(client.clientId) ?? '') + chunk;
          const lines = nextBuf.split('\n');
          const tail = lines.pop() ?? '';
          this.clientBuffers.set(client.clientId, tail);

          for (let i = 0; i < lines.length; i++) {
            const line = lines[i].trim();
            if (line.length === 0) {
              continue;
            }
            try {
              const req = JSON.parse(line) as RpcRequest;
              this.vpnService.onTcpMessageRequest(client, req).catch((err: Error) => {
                hilog.error(DOMAIN, TAG, 'onTcpMessageRequest error: %{public}s', err.message);
              });
            } catch (parseErr) {
              hilog.error(DOMAIN, TAG, 'RPC request JSON parse failed: %{public}s', formatBusinessError(parseErr as Object));
            }
          }
        });

        const cleanupClient = () => {
          try { client.off('message'); } catch (_) {}
          try { client.off('close'); } catch (_) {}
          try { client.off('error'); } catch (_) {}
          this.clientPool.delete(client.clientId);
          this.clientBuffers.delete(client.clientId);
          this.clientDecoders.delete(client.clientId);
          this.vpnService.onTcpClientClosed(client.clientId);
        };

        client.on('close', () => {
          cleanupClient();
        });
        client.on('error', () => {
          cleanupClient();
        });
      });

      writeFile(portPath, this.textEncoder.encodeInto(String(port)));
      await this.lockVpn(requestId);
      hilog.info(DOMAIN, TAG, 'TCP IPC listening on 127.0.0.1:%{public}d requestId=%{public}d', port, requestId);
    } catch (e) {
      hilog.error(DOMAIN, TAG, 'startService failure: %{public}s', formatBusinessError(e as Object));
      try {
        if (await fileIo.access(portPath)) {
          await fileIo.unlink(portPath);
        }
      } catch (cleanErr) {
        hilog.warn(DOMAIN, TAG, 'cleanup after failure error: %{public}s', formatBusinessError(cleanErr as Object));
      }
    }
  }

  async lockVpn(local: number) {
    let lockPath = this.vpnService.context.filesDir + '/vpn_ipc.lock';
    let encoder = new util.TextEncoder();
    writeFile(lockPath, encoder.encodeInto(local + ""));
  }

  async startVpn() {
    await this.vpnService.startVpn();
  }

  stopVpn() {
    this.vpnService.stopVpn();
  }

  async destroy() {
    this.clientPool.forEach((client) => {
      try { client.off('message'); } catch (_) {}
      try { client.off('close'); } catch (_) {}
      try { client.off('error'); } catch (_) {}
      try { client.close(); } catch (_) {}
    });
    this.clientPool.clear();
    this.clientBuffers.clear();
    this.clientDecoders.clear();
    try { this.tcpServer.off('connect'); } catch (_) {}
    this.vpnService.stopVpn();
    const portPath = this.vpnService.context.filesDir + '/vpn_ipc_port.txt';
    const lockPath = this.vpnService.context.filesDir + '/vpn_ipc.lock';
    for (let path of [portPath, lockPath]) {
      try {
        if (await fileIo.access(path)) {
          await fileIo.unlink(path);
        }
      } catch (_) {}
    }
  }
}
