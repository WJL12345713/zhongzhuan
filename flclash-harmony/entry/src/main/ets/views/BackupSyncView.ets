import { common } from '@kit.AbilityKit';
import { formatErrorMessage } from 'proxy_core';
import { DesignTokens, SubPageHeader } from '../components/DesignComponents';
import { BackupSyncService, WebDavConfig } from '../service/BackupSyncService';
import { BackupRestoreSummary, FlClashController } from '../service/FlClashController';
import { SettingsStore } from '../service/SettingsStore';
import { ThemePalette, ThemeService } from '../service/ThemeService';
import { formatDateTime } from '../utils/FormatUtils';

@Component
export struct BackupSyncView {
  onBack: () => void = () => {};

  @StorageProp('themeId') themeId: string = 'indigo';
  @StorageProp('isDark') isDark: boolean = false;
  @StorageProp('pureBlack') pureBlack: boolean = false;

  @State webdavUrl: string = '';
  @State webdavUsername: string = '';
  @State webdavPassword: string = '';
  @State webdavPath: string = 'FlClash/flclash-backup.json';
  @State replaceExisting: boolean = false;
  @State lastBackupTime: number = 0;
  @State busyAction: string = '';
  @State statusMsg: string = '';
  @State statusIsError: boolean = false;

  private controller: FlClashController = FlClashController.get();

  aboutToAppear(): void {
    const s = SettingsStore.cached();
    this.webdavUrl = s.webdavUrl;
    this.webdavUsername = s.webdavUsername;
    this.webdavPassword = s.webdavPassword;
    this.webdavPath = s.webdavPath.length > 0 ? s.webdavPath : 'FlClash/flclash-backup.json';
    this.lastBackupTime = s.lastBackupTime;
  }

  private palette(): ThemePalette {
    return ThemeService.getPalette(this.themeId, this.isDark, this.pureBlack);
  }

  private setStatus(msg: string, isError: boolean): void {
    this.statusMsg = msg;
    this.statusIsError = isError;
    try {
      this.getUIContext().getPromptAction().showToast({ message: msg, duration: 2400 });
    } catch (_) {}
  }

  private currentWebDavConfig(): WebDavConfig {
    return {
      url: this.webdavUrl,
      username: this.webdavUsername,
      password: this.webdavPassword,
      path: this.webdavPath
    };
  }

  private async saveWebDavPrefs(updateBackupTime: boolean = false): Promise<void> {
    const ctx = this.getUIContext().getHostContext() as common.Context;
    const prev = SettingsStore.cached();
    const nowTs = updateBackupTime ? Date.now() : prev.lastBackupTime;
    await SettingsStore.save(ctx, {
      currentProfileId: prev.currentProfileId,
      themeId: prev.themeId,
      themeMode: prev.themeMode,
      pureBlack: prev.pureBlack,
      proxiesViewMode: prev.proxiesViewMode,
      proxiesSort: prev.proxiesSort,
      proxiesCompact: prev.proxiesCompact,
      hideTimeoutProxies: prev.hideTimeoutProxies,
      onlyProxyTraffic: prev.onlyProxyTraffic,
      accessControlEnabled: prev.accessControlEnabled,
      accessControlMode: prev.accessControlMode,
      accessControlPackages: prev.accessControlPackages.slice(),
      testUrl: prev.testUrl,
      clashConfigJson: prev.clashConfigJson,
      webdavUrl: this.webdavUrl.trim(),
      webdavUsername: this.webdavUsername.trim(),
      webdavPassword: this.webdavPassword,
      webdavPath: BackupSyncService.normalizeRemotePath(this.webdavPath),
      lastBackupTime: nowTs,
      lastSubscriptionRefreshTime: prev.lastSubscriptionRefreshTime,
      globalCustomRules: prev.globalCustomRules.slice()
    });
    if (updateBackupTime) {
      this.lastBackupTime = nowTs;
    }
  }

  private async handleSaveConfig(): Promise<void> {
    if (this.busyAction.length > 0) {
      return;
    }
    this.busyAction = 'save';
    try {
      await this.saveWebDavPrefs(false);
      this.setStatus('WebDAV 配置已保存', false);
    } catch (error) {
      this.setStatus(formatErrorMessage(error as Object, '保存失败'), true);
    } finally {
      this.busyAction = '';
    }
  }

  private async handleTestConnection(): Promise<void> {
    if (this.busyAction.length > 0) {
      return;
    }
    this.busyAction = 'test';
    try {
      await this.saveWebDavPrefs(false);
      const msg = await BackupSyncService.testConnection(this.currentWebDavConfig());
      this.setStatus(msg, false);
    } catch (error) {
      this.setStatus(formatErrorMessage(error as Object, '连接测试失败'), true);
    } finally {
      this.busyAction = '';
    }
  }

  private async handleWebDavUpload(): Promise<void> {
    if (this.busyAction.length > 0) {
      return;
    }
    this.busyAction = 'upload';
    try {
      await this.saveWebDavPrefs(false);
      const json = await this.controller.exportBackupJson();
      await BackupSyncService.uploadBackup(this.currentWebDavConfig(), json);
      await this.saveWebDavPrefs(true);
      this.setStatus('已备份并上传到 WebDAV', false);
    } catch (error) {
      this.setStatus(formatErrorMessage(error as Object, '云端备份失败'), true);
    } finally {
      this.busyAction = '';
    }
  }

  private async applyRestoredJson(json: string, sourceLabel: string): Promise<void> {
    const summary: BackupRestoreSummary = await this.controller.importBackupJson(json, this.replaceExisting);
    const refreshed = SettingsStore.cached();
    if (refreshed.webdavUrl.length > 0) {
      this.webdavUrl = refreshed.webdavUrl;
    }
    if (refreshed.webdavUsername.length > 0) {
      this.webdavUsername = refreshed.webdavUsername;
    }
    if (refreshed.webdavPassword.length > 0) {
      this.webdavPassword = refreshed.webdavPassword;
    }
    if (refreshed.webdavPath.length > 0) {
      this.webdavPath = refreshed.webdavPath;
    }
    this.setStatus(`${sourceLabel}完成：导入 ${summary.profileCount} 个订阅配置`, false);
  }

  private async handleWebDavRestore(): Promise<void> {
    if (this.busyAction.length > 0) {
      return;
    }
    this.busyAction = 'download';
    try {
      await this.saveWebDavPrefs(false);
      const json = await BackupSyncService.downloadBackup(this.currentWebDavConfig());
      await this.applyRestoredJson(json, '云端恢复');
    } catch (error) {
      this.setStatus(formatErrorMessage(error as Object, '云端恢复失败'), true);
    } finally {
      this.busyAction = '';
    }
  }

  private async handleLocalExport(): Promise<void> {
    if (this.busyAction.length > 0) {
      return;
    }
    this.busyAction = 'local_export';
    try {
      const ctx = this.getUIContext().getHostContext() as common.Context;
      const json = await this.controller.exportBackupJson();
      const saved = await BackupSyncService.exportLocalJson(ctx, json);
      if (saved) {
        await this.saveWebDavPrefs(true);
        this.setStatus('已导出完整配置备份文件', false);
      }
    } catch (error) {
      this.setStatus(formatErrorMessage(error as Object, '本地导出失败'), true);
    } finally {
      this.busyAction = '';
    }
  }

  private async handleLocalImport(): Promise<void> {
    if (this.busyAction.length > 0) {
      return;
    }
    this.busyAction = 'local_import';
    try {
      const ctx = this.getUIContext().getHostContext() as common.Context;
      const json = await BackupSyncService.importLocalJson(ctx);
      if (json !== undefined) {
        await this.applyRestoredJson(json, '本地恢复');
      }
    } catch (error) {
      this.setStatus(formatErrorMessage(error as Object, '本地恢复失败'), true);
    } finally {
      this.busyAction = '';
    }
  }

  build() {
    Column() {
      SubPageHeader({
        title: '配置备份与同步',
        primaryColor: this.palette().primary,
        textPrimaryColor: this.palette().textPrimary,
        chipBgColor: this.palette().chipBg,
        onBack: () => {
          this.onBack();
        }
      })

      Scroll() {
        Column({ space: 14 }) {
          if (this.statusMsg.length > 0) {
            Row({ space: 8 }) {
              SymbolGlyph(this.statusIsError ? $r('sys.symbol.exclamationmark_circle') : $r('sys.symbol.checkmark_circle'))
                .fontSize(16)
                .fontColor([this.statusIsError ? this.palette().danger : this.palette().success])
              Text(this.statusMsg)
                .fontSize(13)
                .fontColor(this.statusIsError ? this.palette().danger : this.palette().textPrimary)
                .layoutWeight(1)
            }
            .width('100%')
            .padding(12)
            .borderRadius(DesignTokens.RADIUS_LG)
            .backgroundColor(this.palette().cardBg)
            .border({ width: 1, color: this.statusIsError ? this.palette().danger : this.palette().divider })
          }

          Column({ space: 12 }) {
            Row() {
              Column({ space: 3 }) {
                Text('本地导入与导出')
                  .fontSize(15)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(this.palette().textPrimary)
                Text('打包所有订阅配置、策略选择、自定义规则与内核设置')
                  .fontSize(12)
                  .fontColor(this.palette().textSecondary)
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)
            }
            .width('100%')

            Row() {
              Column({ space: 2 }) {
                Text('恢复时清空现有订阅')
                  .fontSize(14)
                  .fontColor(this.palette().textPrimary)
                Text('关闭则按 ID 合并更新，开启则完全替换为备份内容')
                  .fontSize(11)
                  .fontColor(this.palette().textSecondary)
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)

              Toggle({ type: ToggleType.Switch, isOn: this.replaceExisting })
                .selectedColor(this.palette().primary)
                .onChange((val: boolean) => {
                  this.replaceExisting = val;
                })
            }
            .width('100%')

            Row({ space: 10 }) {
              Button(this.busyAction === 'local_export' ? '导出中...' : '导出到文件')
                .constraintSize({ minHeight: 42 })
                .layoutWeight(1)
                .fontSize(14)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.palette().onPrimary)
                .backgroundColor(this.palette().primary)
                .borderRadius(DesignTokens.RADIUS_PILL)
                .enabled(this.busyAction.length === 0)
                .onClick(() => {
                  this.handleLocalExport();
                })

              Button(this.busyAction === 'local_import' ? '恢复中...' : '从文件恢复')
                .constraintSize({ minHeight: 42 })
                .layoutWeight(1)
                .fontSize(14)
                .fontColor(this.palette().primary)
                .backgroundColor(this.palette().chipBg)
                .borderRadius(DesignTokens.RADIUS_PILL)
                .enabled(this.busyAction.length === 0)
                .onClick(() => {
                  this.handleLocalImport();
                })
            }
            .width('100%')
          }
          .width('100%')
          .padding(16)
          .borderRadius(DesignTokens.RADIUS_XL)
          .backgroundColor(this.palette().cardBg)
          .border({ width: 1, color: this.palette().divider })

          Column({ space: 12 }) {
            Row() {
              Column({ space: 3 }) {
                Text('WebDAV 云端同步')
                  .fontSize(15)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(this.palette().textPrimary)
                Text(this.lastBackupTime > 0 ? `上次备份: ${formatDateTime(this.lastBackupTime)}` : '支持坚果云、Nextcloud、AList 等标准 WebDAV 服务')
                  .fontSize(12)
                  .fontColor(this.palette().textSecondary)
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)
            }
            .width('100%')

            Column({ space: 6 }) {
              Text('服务器地址')
                .fontSize(12)
                .fontColor(this.palette().textSecondary)
                .width('100%')
              TextInput({ text: this.webdavUrl, placeholder: 'https://dav.jianguoyun.com/dav/' })
                .constraintSize({ minHeight: 42 })
                .fontSize(14)
                .fontColor(this.palette().textPrimary)
                .placeholderColor(this.palette().textSecondary)
                .backgroundColor(this.palette().chipBg)
                .borderRadius(DesignTokens.RADIUS_MD)
                .onChange((val: string) => {
                  this.webdavUrl = val;
                })
            }
            .width('100%')

            Column({ space: 6 }) {
              Text('用户名')
                .fontSize(12)
                .fontColor(this.palette().textSecondary)
                .width('100%')
              TextInput({ text: this.webdavUsername, placeholder: 'WebDAV 账号或邮箱' })
                .constraintSize({ minHeight: 42 })
                .fontSize(14)
                .fontColor(this.palette().textPrimary)
                .placeholderColor(this.palette().textSecondary)
                .backgroundColor(this.palette().chipBg)
                .borderRadius(DesignTokens.RADIUS_MD)
                .onChange((val: string) => {
                  this.webdavUsername = val;
                })
            }
            .width('100%')

            Column({ space: 6 }) {
              Text('密码 / 应用授权码')
                .fontSize(12)
                .fontColor(this.palette().textSecondary)
                .width('100%')
              TextInput({ text: this.webdavPassword, placeholder: '建议使用应用专用密码' })
                .type(InputType.Password)
                .constraintSize({ minHeight: 42 })
                .fontSize(14)
                .fontColor(this.palette().textPrimary)
                .placeholderColor(this.palette().textSecondary)
                .backgroundColor(this.palette().chipBg)
                .borderRadius(DesignTokens.RADIUS_MD)
                .onChange((val: string) => {
                  this.webdavPassword = val;
                })
            }
            .width('100%')

            Column({ space: 6 }) {
              Text('远端文件路径')
                .fontSize(12)
                .fontColor(this.palette().textSecondary)
                .width('100%')
              TextInput({ text: this.webdavPath, placeholder: 'FlClash/flclash-backup.json' })
                .constraintSize({ minHeight: 42 })
                .fontSize(14)
                .fontColor(this.palette().textPrimary)
                .placeholderColor(this.palette().textSecondary)
                .backgroundColor(this.palette().chipBg)
                .borderRadius(DesignTokens.RADIUS_MD)
                .onChange((val: string) => {
                  this.webdavPath = val;
                })
            }
            .width('100%')

            Row({ space: 10 }) {
              Button(this.busyAction === 'save' ? '保存中...' : '保存配置')
                .constraintSize({ minHeight: 40 })
                .layoutWeight(1)
                .fontSize(13)
                .fontColor(this.palette().textPrimary)
                .backgroundColor(this.palette().chipBg)
                .borderRadius(DesignTokens.RADIUS_PILL)
                .enabled(this.busyAction.length === 0)
                .onClick(() => {
                  this.handleSaveConfig();
                })

              Button(this.busyAction === 'test' ? '测试中...' : '测试连接')
                .constraintSize({ minHeight: 40 })
                .layoutWeight(1)
                .fontSize(13)
                .fontColor(this.palette().primary)
                .backgroundColor(this.palette().chipBg)
                .borderRadius(DesignTokens.RADIUS_PILL)
                .enabled(this.busyAction.length === 0)
                .onClick(() => {
                  this.handleTestConnection();
                })
            }
            .width('100%')

            Row({ space: 10 }) {
              Button(this.busyAction === 'upload' ? '上传中...' : '上传到云端')
                .constraintSize({ minHeight: 42 })
                .layoutWeight(1)
                .fontSize(14)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.palette().onPrimary)
                .backgroundColor(this.palette().primary)
                .borderRadius(DesignTokens.RADIUS_PILL)
                .enabled(this.busyAction.length === 0)
                .onClick(() => {
                  this.handleWebDavUpload();
                })

              Button(this.busyAction === 'download' ? '下载中...' : '从云端恢复')
                .constraintSize({ minHeight: 42 })
                .layoutWeight(1)
                .fontSize(14)
                .fontColor(this.palette().primary)
                .backgroundColor(this.palette().chipBg)
                .borderRadius(DesignTokens.RADIUS_PILL)
                .enabled(this.busyAction.length === 0)
                .onClick(() => {
                  this.handleWebDavRestore();
                })
            }
            .width('100%')
          }
          .width('100%')
          .padding(16)
          .borderRadius(DesignTokens.RADIUS_XL)
          .backgroundColor(this.palette().cardBg)
          .border({ width: 1, color: this.palette().divider })
        }
        .width('100%')
        .constraintSize({ maxWidth: 680 })
        .padding({ left: 16, right: 16, top: 8, bottom: 28 })
      }
      .layoutWeight(1)
      .width('100%')
      .scrollBar(BarState.Off)
      .align(Alignment.Top)
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.palette().pageBg)
  }
}
