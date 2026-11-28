import { common } from '@kit.AbilityKit';
import { curves } from '@kit.ArkUI';
import { picker } from '@kit.CoreFileKit';
import { BusinessError, pasteboard } from '@kit.BasicServicesKit';
import { scanBarcode, scanCore } from '@kit.ScanKit';
import { formatErrorMessage, Profile, ProfileType, SubscriptionInfo } from 'proxy_core';
import { DesignTokens, EmptyStateCard } from '../components/DesignComponents';
import { FlClashController } from '../service/FlClashController';
import { ThemePalette, ThemeService } from '../service/ThemeService';
import { formatBytes, formatDateTimeWithSeconds, formatExpireDate } from '../utils/FormatUtils';

@Component
struct ProfileCardItem {
  @Prop profile: Profile = new Profile(ProfileType.Url, '');
  @Prop isUpdating: boolean = false;
  @StorageProp('activeProfileId') activeProfileId: string = '';
  @StorageProp('themeId') themeId: string = 'indigo';
  @StorageProp('isDark') isDark: boolean = false;
  @StorageProp('pureBlack') pureBlack: boolean = false;
  @State pressed: boolean = false;

  onActivate: () => void = () => {};
  onUpdate: () => void = () => {};
  onEdit: () => void = () => {};
  onDelete: () => void = () => {};

  private palette(): ThemePalette {
    return ThemeService.getPalette(this.themeId, this.isDark, this.pureBlack);
  }

  private usedBytes(info: SubscriptionInfo | null): number {
    if (!info) {
      return 0;
    }
    return (info.upload ?? 0) + (info.download ?? 0);
  }

  private progressRatio(info: SubscriptionInfo | null): number {
    if (!info || !info.total || info.total <= 0) {
      return 0;
    }
    const ratio = this.usedBytes(info) / info.total;
    if (ratio < 0) {
      return 0;
    }
    return ratio > 1 ? 1 : ratio;
  }

  build() {
    Column({ space: 12 }) {
      Row({ space: 8 }) {
        Column({ space: 4 }) {
          Row({ space: 6 }) {
            Text(this.profile.name ?? '未命名配置')
              .fontSize(16)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.activeProfileId === this.profile.id ? this.palette().primary : this.palette().textPrimary)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .constraintSize({ maxWidth: '75%' })
            Text(this.profile.type === ProfileType.Url ? 'URL' : '本地')
              .fontSize(12)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.palette().primary)
              .backgroundColor(this.palette().chipBg)
              .borderRadius(DesignTokens.RADIUS_XS)
              .padding({ left: 6, right: 6, top: 2, bottom: 2 })
          }
          Text(`更新于 ${formatDateTimeWithSeconds(this.profile.lastUpdateDate)}`)
            .fontSize(13)
            .fontColor(this.palette().textSecondary)
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        if (this.activeProfileId === this.profile.id) {
          Row({ space: 4 }) {
            SymbolGlyph($r('sys.symbol.checkmark'))
              .fontSize(12)
              .fontColor([this.palette().onPrimary])
            Text('使用中')
              .fontSize(12)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.palette().onPrimary)
          }
          .backgroundColor(this.palette().primary)
          .borderRadius(DesignTokens.RADIUS_PILL)
          .padding({ left: 10, right: 10, top: 4, bottom: 4 })
          .geometryTransition('active_profile_badge', { follow: false })
          .transition(TransitionEffect.OPACITY.combine(TransitionEffect.scale({ x: 0.75, y: 0.75 })))
        }
      }
      .width('100%')

      if (this.profile.subscriptionInfo && this.profile.subscriptionInfo.total > 0) {
        Column({ space: 6 }) {
          Progress({
            value: Math.round(this.progressRatio(this.profile.subscriptionInfo) * 100),
            total: 100,
            type: ProgressType.Linear
          })
            .color(this.palette().primary)
            .backgroundColor(this.palette().chipBg)
            .height(6)
            .width('100%')

          Row() {
            Text(`${formatBytes(this.usedBytes(this.profile.subscriptionInfo))} / ${formatBytes(this.profile.subscriptionInfo.total)}`)
              .fontSize(12)
              .fontColor(this.palette().textSecondary)
            Blank()
            Text(`到期: ${formatExpireDate(this.profile.subscriptionInfo.expire)}`)
              .fontSize(12)
              .fontColor(this.palette().textSecondary)
          }
          .width('100%')
        }
        .width('100%')
      }

      Row({ space: 8 }) {
        if (this.profile.type === ProfileType.Url) {
          Row({ space: 4 }) {
            if (this.isUpdating) {
              LoadingProgress().width(13).height(13).color(this.palette().primary)
            } else {
              SymbolGlyph($r('sys.symbol.arrow_clockwise'))
                .fontSize(13)
                .fontColor([this.palette().primary])
            }
            Text(this.isUpdating ? '更新中' : '更新')
              .fontSize(12)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.palette().primary)
          }
          .backgroundColor(this.palette().chipBg)
          .borderRadius(DesignTokens.RADIUS_MD)
          .padding({ left: 12, right: 12, top: 7, bottom: 7 })
          .onClick(() => {
            this.onUpdate();
          })
        }

        Row({ space: 4 }) {
          SymbolGlyph($r('sys.symbol.square_and_pencil'))
            .fontSize(13)
            .fontColor([this.palette().textPrimary])
          Text('编辑 / 规则')
            .fontSize(12)
            .fontColor(this.palette().textPrimary)
        }
        .backgroundColor(this.palette().chipBg)
        .borderRadius(DesignTokens.RADIUS_MD)
        .padding({ left: 12, right: 12, top: 7, bottom: 7 })
        .onClick(() => {
          this.onEdit();
        })

        Blank()

        Stack({ alignContent: Alignment.Center }) {
          SymbolGlyph($r('sys.symbol.trash'))
            .fontSize(16)
            .fontColor([this.palette().danger])
        }
        .width(34)
        .height(34)
        .borderRadius(DesignTokens.RADIUS_PILL)
        .onClick(() => {
          this.onDelete();
        })
      }
      .width('100%')
    }
    .width('100%')
    .padding(16)
    .borderRadius(DesignTokens.RADIUS_XL)
    .backgroundColor(this.activeProfileId === this.profile.id ? this.palette().selectedBg : this.palette().cardBg)
    .border({
      width: this.activeProfileId === this.profile.id ? 1.5 : 1,
      color: this.activeProfileId === this.profile.id ? this.palette().selectedBorder : this.palette().divider
    })
    .scale({ x: this.pressed ? 0.97 : 1, y: this.pressed ? 0.97 : 1 })
    .animation({ duration: 160, curve: Curve.FastOutSlowIn })
    .onTouch((ev: TouchEvent) => {
      if (ev.type === TouchType.Down) {
        this.pressed = true;
      } else if (ev.type === TouchType.Up || ev.type === TouchType.Cancel) {
        this.pressed = false;
      }
    })
    .onClick(() => {
      this.onActivate();
    })
  }
}

@Component
export struct ProfilesView {
  @Prop isWide: boolean = false;
  onOpenEditor: (profileId: string) => void = () => {};

  @StorageProp('themeId') themeId: string = 'indigo';
  @StorageProp('isDark') isDark: boolean = false;
  @StorageProp('pureBlack') pureBlack: boolean = false;
  @StorageProp('activeProfileId') activeProfileId: string = '';
  @StorageProp('profilesRevision') @Watch('onProfilesRevision') profilesRevision: number = 0;
  @StorageLink('pendingImportUrl') @Watch('onPendingUrl') pendingImportUrl: string = '';

  @State profiles: Profile[] = [];
  @State updatingId: string = '';
  @State showImportSheet: boolean = false;
  @State importUrlText: string = '';
  @State importNameText: string = '';
  @State importBusy: boolean = false;
  @State importErrMsg: string = '';
  @State fabPressed: boolean = false;

  private controller: FlClashController = FlClashController.get();

  aboutToAppear(): void {
    this.reload();
    this.onPendingUrl();
  }

  onProfilesRevision(): void {
    this.reload();
  }

  onPendingUrl(): void {
    if (this.pendingImportUrl.length > 0) {
      const link = this.pendingImportUrl;
      AppStorage.setOrCreate('pendingImportUrl', '');
      this.openImportSheet(link);
    }
  }

  private async reload(): Promise<void> {
    try {
      this.profiles = await this.controller.listProfiles();
    } catch (error) {
      this.toast(formatErrorMessage(error as Object, '加载配置列表失败'));
    }
  }

  private palette(): ThemePalette {
    return ThemeService.getPalette(this.themeId, this.isDark, this.pureBlack);
  }

  private openImportSheet(initialUrl: string = ''): void {
    this.importUrlText = initialUrl;
    this.importNameText = '';
    this.importErrMsg = '';
    this.importBusy = false;
    this.showImportSheet = true;
  }

  private async pasteIntoSheet(): Promise<void> {
    try {
      const board = pasteboard.getSystemPasteboard();
      const data = await board.getData();
      const text = data.getPrimaryText();
      if (text && text.trim().length > 0) {
        this.importUrlText = text.trim();
        this.importErrMsg = '';
      } else {
        this.importErrMsg = '剪贴板中没有文本链接';
      }
    } catch (error) {
      const msg = formatErrorMessage(error as Object, '');
      this.importErrMsg = msg.length > 0 ? `读取剪贴板失败: ${msg}` : '读取剪贴板失败，请长按输入框手动粘贴';
    }
  }

  private async scanQrIntoSheet(): Promise<void> {
    if (this.importBusy) {
      return;
    }
    try {
      const context = this.getUIContext().getHostContext() as common.Context;
      const options: scanBarcode.ScanOptions = {
        scanTypes: [scanCore.ScanType.ALL],
        enableMultiMode: true,
        enableAlbum: true
      };
      const result = await scanBarcode.startScanForResult(context, options);
      const val = (result.originalValue ?? '').trim();
      if (val.length > 0) {
        this.importUrlText = val;
        this.importErrMsg = '';
        this.toast('已识别二维码内容');
      } else {
        this.importErrMsg = '二维码内容为空';
      }
    } catch (error) {
      const bErr = error as BusinessError;
      if (bErr && bErr.code === scanCore.ScanErrorCode.SCAN_SERVICE_CANCELED) {
        return;
      }
      this.importErrMsg = formatErrorMessage(error as Object, '扫码失败');
    }
  }

  private async handleImportUrl(): Promise<void> {
    if (this.importBusy) {
      return;
    }
    this.importBusy = true;
    this.importErrMsg = '';
    try {
      await this.controller.addProfileByUrl(this.importNameText, this.importUrlText);
      await this.reload();
      this.showImportSheet = false;
      this.toast('订阅导入成功');
    } catch (error) {
      this.importErrMsg = formatErrorMessage(error as Object, '导入失败，请检查订阅链接和网络');
    } finally {
      this.importBusy = false;
    }
  }

  private async handleImportFile(): Promise<void> {
    if (this.importBusy) {
      return;
    }
    this.importBusy = true;
    this.importErrMsg = '';
    try {
      const context = this.getUIContext().getHostContext() as common.Context;
      const filePicker = new picker.DocumentViewPicker(context);
      const options = new picker.DocumentSelectOptions();
      const uris = await filePicker.select(options);
      if (!uris || uris.length === 0) {
        return;
      }
      await this.controller.addProfileByFile(this.importNameText, uris[0]);
      await this.reload();
      this.showImportSheet = false;
      this.toast('本地配置已导入');
    } catch (error) {
      this.importErrMsg = formatErrorMessage(error as Object, '读取本地配置失败');
    } finally {
      this.importBusy = false;
    }
  }

  private async handleUpdate(p: Profile): Promise<void> {
    if (p.type !== ProfileType.Url || this.updatingId.length > 0) {
      return;
    }
    this.updatingId = p.id;
    try {
      await this.controller.updateProfile(p.id);
      await this.reload();
      this.toast(`已更新: ${p.name ?? '配置'}`);
    } catch (error) {
      const msg = formatErrorMessage(error as Object, '订阅更新失败');
      this.toast(`更新失败: ${msg}`);
    } finally {
      this.updatingId = '';
    }
  }

  private async handleActivate(p: Profile): Promise<void> {
    const prevId = this.activeProfileId;
    this.getUIContext().animateTo({ curve: curves.springMotion(0.34, 0.80) }, () => {
      AppStorage.setOrCreate('activeProfileId', p.id);
    });
    try {
      await this.controller.activateProfile(p.id);
      await this.reload();
      this.toast(`已切换配置: ${p.name ?? '未命名配置'}`);
    } catch (error) {
      this.getUIContext().animateTo({ curve: curves.springMotion(0.34, 0.80) }, () => {
        AppStorage.setOrCreate('activeProfileId', prevId);
      });
      this.toast(formatErrorMessage(error as Object, '切换配置失败'));
    }
  }

  private confirmDelete(p: Profile): void {
    this.getUIContext().showAlertDialog({
      title: '删除配置',
      message: `确认删除“${p.name ?? '未命名配置'}”吗？`,
      primaryButton: {
        value: '取消',
        action: () => {}
      },
      secondaryButton: {
        value: '删除',
        fontColor: this.palette().danger,
        action: async () => {
          try {
            await this.controller.deleteProfile(p.id);
            await this.reload();
          } catch (error) {
            this.toast(formatErrorMessage(error as Object, '删除失败'));
          }
        }
      }
    });
  }

  private toast(msg: string): void {
    try {
      this.getUIContext().getPromptAction().showToast({ message: msg, duration: 2200 });
    } catch (_) {
      // ignore
    }
  }

  @Builder
  ImportSheetBuilder() {
    Column({ space: 14 }) {
      TextInput({ text: this.importUrlText, placeholder: '订阅链接 (http/https/clash://) 或粘贴节点/YAML' })
        .constraintSize({ minHeight: 46 })
        .fontSize(14)
        .fontColor(this.palette().textPrimary)
        .placeholderColor(this.palette().textSecondary)
        .backgroundColor(this.palette().chipBg)
        .borderRadius(DesignTokens.RADIUS_MD)
        .onChange((val: string) => {
          this.importUrlText = val;
          if (this.importErrMsg.length > 0) {
            this.importErrMsg = '';
          }
        })

      Row({ space: 8 }) {
        TextInput({ text: this.importNameText, placeholder: '配置名称（可选）' })
          .constraintSize({ minHeight: 44 })
          .fontSize(14)
          .fontColor(this.palette().textPrimary)
          .placeholderColor(this.palette().textSecondary)
          .backgroundColor(this.palette().chipBg)
          .borderRadius(DesignTokens.RADIUS_MD)
          .layoutWeight(1)
          .onChange((val: string) => {
            this.importNameText = val;
          })

        Button({ type: ButtonType.Normal }) {
          Row({ space: 4 }) {
            SymbolGlyph($r('sys.symbol.line_viewfinder'))
              .fontSize(15)
              .fontColor([this.palette().primary])
            Text('扫码')
              .fontSize(13)
              .fontColor(this.palette().primary)
          }
          .padding({ left: 10, right: 10 })
        }
        .constraintSize({ minHeight: 44 })
        .borderRadius(DesignTokens.RADIUS_MD)
        .backgroundColor(this.palette().chipBg)
        .enabled(!this.importBusy)
        .onClick(() => {
          this.scanQrIntoSheet();
        })

        PasteButton({
          icon: PasteIconStyle.LINES,
          text: PasteDescription.PASTE,
          buttonType: ButtonType.Normal
        })
          .constraintSize({ minHeight: 44 })
          .padding({ left: 12, right: 12 })
          .borderRadius(DesignTokens.RADIUS_MD)
          .iconSize(15)
          .fontSize(13)
          .fontColor(this.palette().primary)
          .iconColor(this.palette().primary)
          .backgroundColor(this.palette().chipBg)
          .onClick((_event: ClickEvent, result: PasteButtonOnClickResult) => {
            if (result === PasteButtonOnClickResult.SUCCESS) {
              this.pasteIntoSheet();
            } else {
              this.importErrMsg = '无法读取剪贴板，请长按输入框直接粘贴';
            }
          })
      }
      .width('100%')

      if (this.importErrMsg.length > 0) {
        Text(this.importErrMsg)
          .fontSize(12)
          .fontColor(this.palette().danger)
          .width('100%')
          .padding(10)
          .borderRadius(DesignTokens.RADIUS_MD)
          .backgroundColor(this.palette().chipBg)
      }

      Row({ space: 10 }) {
        Button('本地文件')
          .constraintSize({ minHeight: 44 })
          .layoutWeight(1)
          .fontSize(14)
          .fontColor(this.palette().primary)
          .backgroundColor(this.palette().chipBg)
          .borderRadius(DesignTokens.RADIUS_PILL)
          .enabled(!this.importBusy)
          .onClick(() => {
            this.handleImportFile();
          })

        Button(this.importBusy ? '导入中...' : '立即导入')
          .constraintSize({ minHeight: 44 })
          .layoutWeight(1)
          .fontSize(14)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.palette().onPrimary)
          .backgroundColor(this.palette().primary)
          .borderRadius(DesignTokens.RADIUS_PILL)
          .enabled(!this.importBusy)
          .onClick(() => {
            this.handleImportUrl();
          })
      }
      .width('100%')
      .padding({ top: 4 })
    }
    .width('100%')
    .padding({ left: 20, right: 20, top: 8, bottom: 28 })
  }

  build() {
    Stack({ alignContent: Alignment.BottomEnd }) {
      Column({ space: 10 }) {
        Row() {
          Text('配置')
            .fontSize(26)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.palette().textPrimary)
          Blank()
          Text(`${this.profiles.length} 个配置`)
            .fontSize(14)
            .fontColor(this.palette().textSecondary)
        }
        .width('100%')
        .padding({ left: 16, right: 16, top: 6 })

        if (this.profiles.length === 0) {
          Column() {
            EmptyStateCard({
              symbol: $r('sys.symbol.folder_badge_plus'),
              title: '还没有订阅配置',
              subtitle: '支持导入订阅链接、代理节点或本地 YAML 配置文件',
              actionLabel: '导入配置',
              primaryColor: this.palette().primary,
              onPrimaryColor: this.palette().onPrimary,
              textPrimaryColor: this.palette().textPrimary,
              textSecondaryColor: this.palette().textSecondary,
              chipBgColor: this.palette().chipBg,
              onAction: () => {
                this.openImportSheet();
              }
            })
          }
          .layoutWeight(1)
          .width('100%')
          .justifyContent(FlexAlign.Center)
        } else {
          List({ space: 12 }) {
            ForEach(this.profiles, (p: Profile) => {
              ListItem() {
                ProfileCardItem({
                  profile: p,
                  isUpdating: this.updatingId === p.id,
                  onActivate: () => {
                    this.handleActivate(p);
                  },
                  onUpdate: () => {
                    this.handleUpdate(p);
                  },
                  onEdit: () => {
                    this.onOpenEditor(p.id);
                  },
                  onDelete: () => {
                    this.confirmDelete(p);
                  }
                })
              }
              .transition(
                TransitionEffect.OPACITY
                  .combine(TransitionEffect.translate({ y: 12 }))
                  .animation({ duration: 240, curve: Curve.FastOutSlowIn })
              )
            }, (p: Profile) => p.id)
          }
          .layoutWeight(1)
          .width('100%')
          .constraintSize({ maxWidth: this.isWide ? 820 : 640 })
          .padding({ left: 16, right: 16, bottom: 84 })
          .scrollBar(BarState.Off)
        }
      }
      .width('100%')
      .height('100%')
      .backgroundColor(this.palette().pageBg)

      Button({ type: ButtonType.Capsule }) {
        Row({ space: 6 }) {
          SymbolGlyph($r('sys.symbol.plus'))
            .fontSize(16)
            .fontColor([this.palette().onPrimary])
          Text('添加')
            .fontSize(14)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.palette().onPrimary)
        }
        .padding({ left: 18, right: 18, top: 10, bottom: 10 })
      }
      .constraintSize({ minHeight: 46 })
      .backgroundColor(this.palette().primary)
      .margin({ right: 20, bottom: 20 })
      .shadow({ radius: 12, color: '#28000000', offsetY: 4 })
      .renderGroup(true)
      .scale({ x: this.fabPressed ? 0.90 : 1, y: this.fabPressed ? 0.90 : 1 })
      .animation({ duration: 150, curve: Curve.FastOutSlowIn })
      .onTouch((ev: TouchEvent) => {
        if (ev.type === TouchType.Down) {
          this.fabPressed = true;
        } else if (ev.type === TouchType.Up || ev.type === TouchType.Cancel) {
          this.fabPressed = false;
        }
      })
      .onClick(() => {
        this.openImportSheet();
      })
    }
    .width('100%')
    .height('100%')
    .bindSheet($$this.showImportSheet, this.ImportSheetBuilder(), {
      detents: [SheetSize.MEDIUM, SheetSize.LARGE],
      dragBar: true,
      showClose: true,
      backgroundColor: this.palette().surfaceBg,
      title: { title: '导入配置', subtitle: '订阅链接、单节点或本地 YAML' },
      onDisappear: () => {
        this.showImportSheet = false;
      }
    })
  }
}
