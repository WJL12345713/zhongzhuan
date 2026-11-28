import { common } from '@kit.AbilityKit';
import { DesignTokens, SubPageHeader } from '../components/DesignComponents';
import { SettingsStore } from '../service/SettingsStore';
import { ThemePalette, ThemePreset, ThemeService } from '../service/ThemeService';

interface ModeChoice {
  key: 'system' | 'light' | 'dark';
  label: string;
}

@Component
export struct ThemeView {
  onBack: () => void = () => {};

  @StorageProp('themeId') themeId: string = 'indigo';
  @StorageProp('themeMode') themeMode: string = 'system';
  @StorageProp('isDark') isDark: boolean = false;
  @StorageProp('pureBlack') pureBlack: boolean = false;
  @StorageProp('systemDark') systemDark: boolean = false;

  private palette(): ThemePalette {
    return ThemeService.getPalette(this.themeId, this.isDark, this.pureBlack);
  }

  private modes(): ModeChoice[] {
    return [
      { key: 'system', label: '跟随系统' },
      { key: 'light', label: '浅色' },
      { key: 'dark', label: '深色' }
    ];
  }

  private async updateTheme(nextThemeId: string, nextMode: 'system' | 'light' | 'dark', nextPureBlack: boolean): Promise<void> {
    try {
      const context = this.getUIContext().getHostContext() as common.Context;
      const settings = SettingsStore.cached();
      settings.themeId = nextThemeId;
      settings.themeMode = nextMode;
      settings.pureBlack = nextPureBlack;
      await SettingsStore.save(context, settings);

      const resolvedDark = ThemeService.resolveDark(nextMode, this.systemDark);
      AppStorage.setOrCreate('themeId', nextThemeId);
      AppStorage.setOrCreate('themeMode', nextMode);
      AppStorage.setOrCreate('pureBlack', nextPureBlack);
      AppStorage.setOrCreate('isDark', resolvedDark);
      await ThemeService.applySystemBars(context, ThemeService.getPalette(nextThemeId, resolvedDark, nextPureBlack), resolvedDark);
    } catch (_) {
      // ignore
    }
  }

  build() {
    Column({ space: 12 }) {
      SubPageHeader({
        title: '外观与主题',
        primaryColor: this.palette().primary,
        textPrimaryColor: this.palette().textPrimary,
        chipBgColor: this.palette().chipBg,
        onBack: this.onBack
      })

      Scroll() {
        Column({ space: 14 }) {
          Column({ space: 10 }) {
            Text('主题预览')
              .fontSize(13)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.palette().primary)
              .width('100%')

            Column({ space: 8 }) {
              Row() {
                Text('FlClash Harmony')
                  .fontSize(15)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(this.palette().onPrimaryContainer)
                Blank()
                Text(this.palette().name)
                  .fontSize(12)
                  .fontColor(this.palette().primary)
              }
              .width('100%')

              Row({ space: 8 }) {
                Text('Rule')
                  .fontSize(12)
                  .fontColor(this.palette().onPrimary)
                  .backgroundColor(this.palette().primary)
                  .borderRadius(DesignTokens.RADIUS_PILL)
                  .padding({ left: 10, right: 10, top: 4, bottom: 4 })
                Text('香港 01 · 36ms')
                  .fontSize(12)
                  .fontColor(this.palette().success)
                  .backgroundColor(this.palette().surfaceBg)
                  .borderRadius(DesignTokens.RADIUS_PILL)
                  .padding({ left: 10, right: 10, top: 4, bottom: 4 })
              }
              .width('100%')
            }
            .width('100%')
            .padding(14)
            .borderRadius(DesignTokens.RADIUS_MD)
            .backgroundColor(this.palette().primaryContainer)
          }
          .width('100%')
          .padding(16)
          .borderRadius(DesignTokens.RADIUS_XL)
          .backgroundColor(this.palette().cardBg)
          .border({ width: 1, color: this.palette().divider })

          Column({ space: 12 }) {
            Text('深色模式')
              .fontSize(13)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.palette().primary)
              .width('100%')

            Row({ space: 8 }) {
              ForEach(this.modes(), (m: ModeChoice) => {
                Button(m.label)
                  .layoutWeight(1)
                  .constraintSize({ minHeight: 40 })
                  .fontSize(13)
                  .fontColor(this.themeMode === m.key ? this.palette().onPrimary : this.palette().textPrimary)
                  .backgroundColor(this.themeMode === m.key ? this.palette().primary : this.palette().chipBg)
                  .borderRadius(DesignTokens.RADIUS_MD)
                  .onClick(() => {
                    this.updateTheme(this.themeId, m.key, this.pureBlack);
                  })
              }, (m: ModeChoice) => m.key)
            }
            .width('100%')

            Row() {
              Column({ space: 2 }) {
                Text('纯黑 OLED 深色背景')
                  .fontSize(14)
                  .fontColor(this.palette().textPrimary)
                Text('在深色模式下将背景设为纯黑 (#000000)')
                  .fontSize(12)
                  .fontColor(this.palette().textSecondary)
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)

              Toggle({ type: ToggleType.Switch, isOn: this.pureBlack })
                .selectedColor(this.palette().primary)
                .onChange((isOn: boolean) => {
                  const mode = this.themeMode as 'system' | 'light' | 'dark';
                  this.updateTheme(this.themeId, mode, isOn);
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
            Text('主题色彩')
              .fontSize(13)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.palette().primary)
              .width('100%')

            Grid() {
              ForEach(ThemeService.presets(), (preset: ThemePreset) => {
                GridItem() {
                  Column({ space: 6 }) {
                    Circle({ width: 32, height: 32 })
                      .fill(preset.swatch)
                      .border({
                        width: this.themeId === preset.id ? 3 : 0,
                        color: this.palette().textPrimary
                      })
                    Text(preset.name)
                      .fontSize(12)
                      .fontColor(this.themeId === preset.id ? this.palette().primary : this.palette().textSecondary)
                      .maxLines(1)
                  }
                  .width('100%')
                  .padding({ top: 10, bottom: 10 })
                  .borderRadius(DesignTokens.RADIUS_MD)
                  .backgroundColor(this.themeId === preset.id ? this.palette().selectedBg : this.palette().chipBg)
                  .onClick(() => {
                    const mode = this.themeMode as 'system' | 'light' | 'dark';
                    this.updateTheme(preset.id, mode, this.pureBlack);
                  })
                }
              }, (preset: ThemePreset) => preset.id)
            }
            .columnsTemplate('1fr 1fr 1fr')
            .columnsGap(10)
            .rowsGap(10)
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
