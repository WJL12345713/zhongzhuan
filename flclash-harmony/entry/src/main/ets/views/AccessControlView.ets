import { common } from '@kit.AbilityKit';
import { DesignTokens, EmptyStateCard, SubPageHeader } from '../components/DesignComponents';
import { FlClashController } from '../service/FlClashController';
import { SettingsStore } from '../service/SettingsStore';
import { ThemePalette, ThemeService } from '../service/ThemeService';

interface QuickPackagePreset {
  label: string;
  pkg: string;
}

@Component
export struct AccessControlView {
  onBack: () => void = () => {};

  @StorageProp('themeId') themeId: string = 'indigo';
  @StorageProp('isDark') isDark: boolean = false;
  @StorageProp('pureBlack') pureBlack: boolean = false;

  @State enabledFlag: boolean = false;
  @State mode: 'AcceptSelected' | 'RejectSelected' = 'RejectSelected';
  @State packages: string[] = [];
  @State inputPkg: string = '';

  private controller: FlClashController = FlClashController.get();

  aboutToAppear(): void {
    const s = SettingsStore.cached();
    this.enabledFlag = s.accessControlEnabled;
    this.mode = s.accessControlMode;
    this.packages = s.accessControlPackages.slice();
  }

  private palette(): ThemePalette {
    return ThemeService.getPalette(this.themeId, this.isDark, this.pureBlack);
  }

  private quickPresets(): QuickPackagePreset[] {
    return [
      { label: '微信', pkg: 'com.tencent.wechat' },
      { label: 'QQ', pkg: 'com.tencent.mqq' },
      { label: '支付宝', pkg: 'com.alipay.mobile.client' },
      { label: '华为浏览器', pkg: 'com.huawei.hmos.browser' },
      { label: '哔哩哔哩', pkg: 'yylx.danmaku.bili' },
      { label: '小红书', pkg: 'com.xingin.xhs_hos' },
      { label: '抖音', pkg: 'com.ss.hm.ugc.aweme' },
      { label: '高德地图', pkg: 'com.amap.hmapp' }
    ];
  }

  private async persistAndApply(): Promise<void> {
    try {
      const context = this.getUIContext().getHostContext() as common.Context;
      const s = SettingsStore.cached();
      s.accessControlEnabled = this.enabledFlag;
      s.accessControlMode = this.mode;
      s.accessControlPackages = this.packages.slice();
      await SettingsStore.save(context, s);
      await this.controller.restartVpnIfRunning();
      this.toast('分应用配置已保存');
    } catch (_) {
      this.toast('保存分应用配置失败');
    }
  }

  private addPackage(pkg: string): void {
    const clean = pkg.trim();
    if (clean.length === 0 || this.packages.indexOf(clean) >= 0) {
      return;
    }
    const next = this.packages.slice();
    next.push(clean);
    this.packages = next;
    this.inputPkg = '';
  }

  private removePackage(pkg: string): void {
    this.packages = this.packages.filter((p: string) => p !== pkg);
  }

  private toast(msg: string): void {
    try {
      this.getUIContext().getPromptAction().showToast({ message: msg, duration: 2000 });
    } catch (_) {
      // ignore
    }
  }

  @Builder
  HeaderTrailing() {
    Button({ type: ButtonType.Capsule }) {
      Row({ space: 4 }) {
        SymbolGlyph($r('sys.symbol.checkmark'))
          .fontSize(14)
          .fontColor([this.palette().onPrimary])
        Text('应用')
          .fontSize(13)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.palette().onPrimary)
      }
      .padding({ left: 14, right: 14, top: 7, bottom: 7 })
    }
    .constraintSize({ minHeight: 36 })
    .backgroundColor(this.palette().primary)
    .onClick(() => {
      this.persistAndApply();
    })
  }

  build() {
    Column({ space: 10 }) {
      SubPageHeader({
        title: '分应用代理',
        primaryColor: this.palette().primary,
        textPrimaryColor: this.palette().textPrimary,
        chipBgColor: this.palette().chipBg,
        onBack: this.onBack,
        trailing: () => {
          this.HeaderTrailing();
        }
      })

      Scroll() {
        Column({ space: 14 }) {
          Column({ space: 12 }) {
            Row() {
              Column({ space: 2 }) {
                Text('启用分应用控制')
                  .fontSize(15)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.palette().textPrimary)
                Text('因鸿蒙沙箱限制无全量应用列表权限，可手动添加包名')
                  .fontSize(12)
                  .fontColor(this.palette().textSecondary)
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)

              Toggle({ type: ToggleType.Switch, isOn: this.enabledFlag })
                .selectedColor(this.palette().primary)
                .onChange((v: boolean) => {
                  this.enabledFlag = v;
                })
            }
            .width('100%')

            Row({ space: 8 }) {
              Button('黑名单（选中不走代理）')
                .layoutWeight(1)
                .constraintSize({ minHeight: 38 })
                .fontSize(12)
                .fontColor(this.mode === 'RejectSelected' ? this.palette().onPrimary : this.palette().textPrimary)
                .backgroundColor(this.mode === 'RejectSelected' ? this.palette().primary : this.palette().chipBg)
                .borderRadius(DesignTokens.RADIUS_MD)
                .onClick(() => { this.mode = 'RejectSelected'; })

              Button('白名单（仅选中走代理）')
                .layoutWeight(1)
                .constraintSize({ minHeight: 38 })
                .fontSize(12)
                .fontColor(this.mode === 'AcceptSelected' ? this.palette().onPrimary : this.palette().textPrimary)
                .backgroundColor(this.mode === 'AcceptSelected' ? this.palette().primary : this.palette().chipBg)
                .borderRadius(DesignTokens.RADIUS_MD)
                .onClick(() => { this.mode = 'AcceptSelected'; })
            }
            .width('100%')
          }
          .width('100%')
          .padding(16)
          .borderRadius(DesignTokens.RADIUS_XL)
          .backgroundColor(this.palette().cardBg)
          .border({ width: 1, color: this.palette().divider })

          Column({ space: 10 }) {
            Text('添加包名')
              .fontSize(13)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.palette().primary)
              .width('100%')

            Row({ space: 8 }) {
              TextInput({ text: this.inputPkg, placeholder: '例如 com.huawei.hmos.browser' })
                .layoutWeight(1)
                .constraintSize({ minHeight: 42 })
                .fontSize(13)
                .fontColor(this.palette().textPrimary)
                .placeholderColor(this.palette().textSecondary)
                .backgroundColor(this.palette().chipBg)
                .borderRadius(DesignTokens.RADIUS_MD)
                .onChange((v: string) => { this.inputPkg = v; })
              Button({ type: ButtonType.Normal }) {
                Row({ space: 4 }) {
                  SymbolGlyph($r('sys.symbol.plus'))
                    .fontSize(14)
                    .fontColor([this.palette().onPrimary])
                  Text('添加')
                    .fontSize(13)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.palette().onPrimary)
                }
                .padding({ left: 14, right: 14, top: 8, bottom: 8 })
              }
              .constraintSize({ minHeight: 42 })
              .backgroundColor(this.palette().primary)
              .borderRadius(DesignTokens.RADIUS_MD)
              .onClick(() => { this.addPackage(this.inputPkg); })
            }
            .width('100%')

            Text('常见鸿蒙应用快捷添加')
              .fontSize(11)
              .fontColor(this.palette().textSecondary)
              .width('100%')

            Flex({ wrap: FlexWrap.Wrap }) {
              ForEach(this.quickPresets(), (preset: QuickPackagePreset) => {
                Row({ space: 4 }) {
                  SymbolGlyph($r('sys.symbol.plus'))
                    .fontSize(11)
                    .fontColor([this.palette().primary])
                  Text(preset.label)
                    .fontSize(12)
                    .fontColor(this.palette().primary)
                }
                .backgroundColor(this.palette().chipBg)
                .borderRadius(DesignTokens.RADIUS_PILL)
                .padding({ left: 10, right: 12, top: 6, bottom: 6 })
                .margin({ right: 8, bottom: 8 })
                .onClick(() => {
                  this.addPackage(preset.pkg);
                })
              }, (preset: QuickPackagePreset) => preset.pkg)
            }
            .width('100%')
          }
          .width('100%')
          .padding(16)
          .borderRadius(DesignTokens.RADIUS_XL)
          .backgroundColor(this.palette().cardBg)
          .border({ width: 1, color: this.palette().divider })

          Column({ space: 8 }) {
            Text(`已添加包名 (${this.packages.length})`)
              .fontSize(13)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.palette().primary)
              .width('100%')

            if (this.packages.length === 0) {
              EmptyStateCard({
                symbol: $r('sys.symbol.checkmark_shield_fill'),
                title: '包名列表为空',
                subtitle: '请从上方选择常见应用或手动输入鸿蒙应用包名',
                primaryColor: this.palette().primary,
                onPrimaryColor: this.palette().onPrimary,
                textPrimaryColor: this.palette().textPrimary,
                textSecondaryColor: this.palette().textSecondary,
                chipBgColor: this.palette().chipBg
              })
            } else {
              ForEach(this.packages, (pkg: string) => {
                Row() {
                  Text(pkg)
                    .fontSize(13)
                    .fontColor(this.palette().textPrimary)
                    .layoutWeight(1)
                  Stack({ alignContent: Alignment.Center }) {
                    SymbolGlyph($r('sys.symbol.trash'))
                      .fontSize(15)
                      .fontColor([this.palette().danger])
                  }
                  .width(34)
                  .height(34)
                  .borderRadius(DesignTokens.RADIUS_PILL)
                  .onClick(() => {
                    this.removePackage(pkg);
                  })
                }
                .width('100%')
                .padding({ top: 4, bottom: 4 })
              }, (pkg: string) => pkg)
            }
          }
          .width('100%')
          .padding(16)
          .borderRadius(DesignTokens.RADIUS_XL)
          .backgroundColor(this.palette().cardBg)
          .border({ width: 1, color: this.palette().divider })
        }
        .width('100%')
        .constraintSize({ maxWidth: 680 })
        .padding({ left: 16, right: 16, bottom: 28 })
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
