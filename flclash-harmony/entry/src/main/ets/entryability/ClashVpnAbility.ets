import 'libproxy_core.so';
import { VpnExtensionAbility } from '@kit.NetworkKit';
import { Want } from '@kit.AbilityKit';
import { fileIo as fs } from '@kit.CoreFileKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { DiagLog, SocketStubService } from 'proxy_core';

const DOMAIN: number = 0x0000;
const TAG: string = 'FlClash.Vpn';

export default class ClashVpnAbility extends VpnExtensionAbility {
  private stubService: SocketStubService | undefined = undefined;

  async onCreate(want: Want): Promise<void> {
    try {
      const rawId = want.parameters?.['requestId'];
      const requestId = typeof rawId === 'number' ? rawId : Date.now();
      this.stubService = new SocketStubService(this.context);
      await this.stubService.startService(requestId);
      hilog.info(DOMAIN, TAG, 'ClashVpnAbility started requestId=%{public}d', requestId);
      DiagLog.record(this.context, 'VPN', 'ability_create', `req=${requestId}`);
    } catch (error) {
      const bErr = error as BusinessError;
      const msg = error instanceof Error ? error.message : `code=${bErr?.code ?? ''} ${bErr?.message ?? String(error)}`;
      hilog.error(DOMAIN, TAG, 'ClashVpnAbility onCreate error: %{public}s', msg);
      DiagLog.record(this.context, 'VPN', 'ability_create_err', msg);
    }
  }

  onDestroy(): void {
    hilog.info(DOMAIN, TAG, 'ClashVpnAbility onDestroy');
    DiagLog.record(this.context, 'VPN', 'ability_destroy');
    try {
      this.stubService?.destroy();
    } catch (error) {
      const msg = error instanceof Error ? error.message : String(error);
      hilog.warn(DOMAIN, TAG, 'stub destroy warning: %{public}s', msg);
    }
    const paths = [
      this.context.filesDir + '/vpn_ipc.lock',
      this.context.filesDir + '/vpn_ipc_port.txt'
    ];
    for (let i = 0; i < paths.length; i++) {
      try {
        if (fs.accessSync(paths[i])) {
          fs.unlinkSync(paths[i]);
        }
      } catch (_) {
        // ignore missing lock/port file
      }
    }
  }
}
