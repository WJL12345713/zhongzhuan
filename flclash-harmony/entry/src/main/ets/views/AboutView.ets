import { bundleManager } from '@kit.AbilityKit';
import { DesignTokens, SubPageHeader } from '../components/DesignComponents';
import { ThemePalette, ThemeService } from '../service/ThemeService';

@Component
export struct AboutView {
  onBack: () => void = () => {};

  @StorageProp('themeId') themeId: string = 'indigo';
  @StorageProp('isDark') isDark: boolean = false;
  @StorageProp('pureBlack') pureBlack: boolean = false;
  @StorageProp('coreVersion') coreVersion: string = 'mihomo';
  @State appVersion: string = '1.1.0';
  @State appVersionCode: number = 1000002;

  aboutToAppear(): void {
    try {
      const info = bundleManager.getBundleInfoForSelfSync(bundleManager.BundleFlag.GET_BUNDLE_INFO_DEFAULT);
      if (info.versionName && info.versionName.length > 0) {
        this.appVersion = info.versionName;
      }
      if (info.versionCode > 0) {
        this.appVersionCode = info.versionCode;
      }
    } catch (_) {
      // keep default version info
    }
  }

  private palette(): ThemePalette {
    return ThemeService.getPalette(this.themeId, this.isDark, this.pureBlack);
  }

  build() {
    Column({ space: 12 }) {
      SubPageHeader({
        title: '关于',
        primaryColor: this.palette().primary,
        textPrimaryColor: this.palette().textPrimary,
        chipBgColor: this.palette().chipBg,
        onBack: this.onBack
      })

      Scroll() {
        Column({ space: 14 }) {
          Column({ space: 10 }) {
            Image($r('app.media.start_icon'))
              .width(64)
              .height(64)
              .borderRadius(DesignTokens.RADIUS_LG)
            Text('FlClash Harmony')
              .fontSize(22)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.palette().textPrimary)
            Text(`应用版本 v${this.appVersion} (${this.appVersionCode}) · 内核 ${this.coreVersion}`)
              .fontSize(13)
              .fontColor(this.palette().textSecondary)
          }
          .width('100%')
          .padding(24)
          .borderRadius(DesignTokens.RADIUS_XL)
          .backgroundColor(this.palette().cardBg)
          .border({ width: 1, color: this.palette().divider })

          Column({ space: 10 }) {
            Text('技术架构与开源致谢')
              .fontSize(14)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.palette().primary)
              .width('100%')
            Text('• UI 交互参考 FlClash (chen08209/FlClash)，遵循 HarmonyOS Design 规范采用 Stage 模型 ArkUI 重构。')
              .fontSize(13)
              .fontColor(this.palette().textSecondary)
              .width('100%')
            Text('• 核心代理驱动层与 libflclash.so 来自开源项目 ClashBox (xiaobaigroup/ClashBox) 与 MetaCubeX/mihomo。')
              .fontSize(13)
              .fontColor(this.palette().textSecondary)
              .width('100%')
            Text('• 本应用仅包含未签名构建产物，遵循 GPL-3.0 开源协议。')
              .fontSize(13)
              .fontColor(this.palette().textSecondary)
              .width('100%')
          }
          .width('100%')
          .padding(18)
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
