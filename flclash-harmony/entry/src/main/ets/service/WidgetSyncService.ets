import { common } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';
import { BusinessError } from '@kit.BasicServicesKit';
import { formBindingData, formProvider } from '@kit.FormKit';
import { ProxyMode } from 'proxy_core';
import { formatBytes, formatSpeed } from '../utils/FormatUtils';
import { SettingsStore } from './SettingsStore';
import { ThemeService } from './ThemeService';

export interface WidgetFormState {
  vpnRunning: boolean;
  profileName: string;
  modeLabel: string;
  speedUp: string;
  speedDown: string;
  totalTraffic: string;
  themeColor: string;
}

const WIDGET_PREFS: string = 'flclash_widget_prefs';
const KEY_FORM_IDS: string = 'form_ids_v1';
const KEY_STATE: string = 'widget_state_v1';

export class WidgetSyncService {
  static createDefaultState(): WidgetFormState {
    return {
      vpnRunning: false,
      profileName: '未选择配置',
      modeLabel: '规则',
      speedUp: '0 B/s',
      speedDown: '0 B/s',
      totalTraffic: '0 B',
      themeColor: '#6750A4'
    };
  }

  private static resolveModeLabel(mode: ProxyMode): string {
    if (mode === ProxyMode.Global) {
      return '全局';
    }
    if (mode === ProxyMode.Direct) {
      return '直连';
    }
    return '规则';
  }

  static buildCurrentState(): WidgetFormState {
    const settings = SettingsStore.cached();
    const systemDark = AppStorage.get<boolean>('systemDark') ?? false;
    const isDark = ThemeService.resolveDark(settings.themeMode, systemDark);
    const palette = ThemeService.getPalette(settings.themeId, isDark, settings.pureBlack);
    const running = AppStorage.get<boolean>('vpnRunning') ?? false;
    const profileName = (AppStorage.get<string>('activeProfileName') ?? '').trim();
    const mode = AppStorage.get<ProxyMode>('currentMode') ?? ProxyMode.Rule;
    const speedUp = AppStorage.get<number>('speedUp') ?? 0;
    const speedDown = AppStorage.get<number>('speedDown') ?? 0;
    const totalUp = AppStorage.get<number>('totalUp') ?? 0;
    const totalDown = AppStorage.get<number>('totalDown') ?? 0;
    return {
      vpnRunning: running,
      profileName: profileName.length > 0 ? profileName : '未选择配置',
      modeLabel: WidgetSyncService.resolveModeLabel(mode),
      speedUp: running ? formatSpeed(speedUp) : '0 B/s',
      speedDown: running ? formatSpeed(speedDown) : '0 B/s',
      totalTraffic: formatBytes(totalUp + totalDown),
      themeColor: palette.primary
    };
  }

  private static async readFormIds(store: preferences.Preferences): Promise<string[]> {
    const raw = await store.get(KEY_FORM_IDS, '[]') as string;
    try {
      const parsed = JSON.parse(raw) as string[];
      return Array.isArray(parsed) ? parsed : [];
    } catch (_) {
      return [];
    }
  }

  static async loadState(context: common.Context): Promise<WidgetFormState> {
    try {
      const store = await preferences.getPreferences(context, { name: WIDGET_PREFS });
      const raw = await store.get(KEY_STATE, '') as string;
      if (raw && raw.length > 0) {
        const parsed = JSON.parse(raw) as Partial<WidgetFormState>;
        const def = WidgetSyncService.createDefaultState();
        return {
          vpnRunning: parsed.vpnRunning ?? def.vpnRunning,
          profileName: parsed.profileName ?? def.profileName,
          modeLabel: parsed.modeLabel ?? def.modeLabel,
          speedUp: parsed.speedUp ?? def.speedUp,
          speedDown: parsed.speedDown ?? def.speedDown,
          totalTraffic: parsed.totalTraffic ?? def.totalTraffic,
          themeColor: parsed.themeColor ?? def.themeColor
        };
      }
    } catch (_) {
      // fallback to default
    }
    return WidgetSyncService.createDefaultState();
  }

  static async registerFormId(context: common.Context, formId: string): Promise<void> {
    if (formId.length === 0) {
      return;
    }
    try {
      const store = await preferences.getPreferences(context, { name: WIDGET_PREFS });
      const ids = await WidgetSyncService.readFormIds(store);
      if (!ids.includes(formId)) {
        ids.push(formId);
        await store.put(KEY_FORM_IDS, JSON.stringify(ids));
        await store.flush();
      }
    } catch (_) {}
  }

  static async unregisterFormId(context: common.Context, formId: string): Promise<void> {
    if (formId.length === 0) {
      return;
    }
    try {
      const store = await preferences.getPreferences(context, { name: WIDGET_PREFS });
      const ids = await WidgetSyncService.readFormIds(store);
      const next = ids.filter((id: string) => id !== formId);
      if (next.length !== ids.length) {
        await store.put(KEY_FORM_IDS, JSON.stringify(next));
        await store.flush();
      }
    } catch (_) {}
  }

  static async refreshSingleForm(context: common.Context, formId: string): Promise<void> {
    if (formId.length === 0) {
      return;
    }
    try {
      const state = await WidgetSyncService.loadState(context);
      await formProvider.updateForm(formId, formBindingData.createFormBindingData(state));
    } catch (_) {}
  }

  static async syncForms(context: common.Context, persistState: boolean): Promise<void> {
    try {
      const store = await preferences.getPreferences(context, { name: WIDGET_PREFS });
      const state = WidgetSyncService.buildCurrentState();
      if (persistState) {
        await store.put(KEY_STATE, JSON.stringify(state));
        await store.flush();
      }
      const ids = await WidgetSyncService.readFormIds(store);
      if (ids.length === 0) {
        return;
      }
      const deadIds: string[] = [];
      const bindingData = formBindingData.createFormBindingData(state);
      for (let i = 0; i < ids.length; i++) {
        const fid = ids[i];
        try {
          await formProvider.updateForm(fid, bindingData);
        } catch (err) {
          const bErr = err as BusinessError;
          if (bErr && bErr.code === 16501001) {
            deadIds.push(fid);
          }
        }
      }
      if (deadIds.length > 0) {
        const alive = ids.filter((id: string) => !deadIds.includes(id));
        await store.put(KEY_FORM_IDS, JSON.stringify(alive));
        await store.flush();
      }
    } catch (_) {}
  }
}
