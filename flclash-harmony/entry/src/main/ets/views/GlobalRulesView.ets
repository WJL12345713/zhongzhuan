import { formatErrorMessage } from 'proxy_core';
import { DesignTokens, SubPageHeader } from '../components/DesignComponents';
import { FlClashController } from '../service/FlClashController';
import { SettingsStore } from '../service/SettingsStore';
import { ThemePalette, ThemeService } from '../service/ThemeService';

@Component
export struct GlobalRulesView {
  onBack: () => void = () => {};

  @StorageProp('themeId') themeId: string = 'indigo';
  @StorageProp('isDark') isDark: boolean = false;
  @StorageProp('pureBlack') pureBlack: boolean = false;

  @State rules: string[] = [];
  @State newRuleInput: string = '';
  @State saving: boolean = false;

  private controller: FlClashController = FlClashController.get();

  aboutToAppear(): void {
    const saved = SettingsStore.cached().globalCustomRules;
    this.rules = Array.isArray(saved) ? saved.slice() : [];
  }

  private palette(): ThemePalette {
    return ThemeService.getPalette(this.themeId, this.isDark, this.pureBlack);
  }

  private toast(msg: string): void {
    try {
      this.getUIContext().getPromptAction().showToast({ message: msg, duration: 2200 });
    } catch (_) {}
  }

  private addRule(): void {
    const rule = this.newRuleInput.trim();
    if (rule.length === 0) {
      this.toast('请输入规则内容');
      return;
    }
    if (!rule.includes(',')) {
      this.toast('规则格式需包含逗号，例如 DOMAIN-SUFFIX,example.com,DIRECT');
      return;
    }
    if (!this.rules.includes(rule)) {
      this.rules = [rule, ...this.rules];
    }
    this.newRuleInput = '';
  }

  private removeRule(idx: number): void {
    const next = this.rules.slice();
    next.splice(idx, 1);
    this.rules = next;
  }

  private async handleSaveAll(): Promise<void> {
    if (this.saving) {
      return;
    }
    this.saving = true;
    try {
      await this.controller.saveGlobalCustomRules(this.rules);
      this.toast('全局规则已保存并同步到所有配置');
      this.onBack();
    } catch (error) {
      this.toast(`应用失败: ${formatErrorMessage(error as Object, '')}`);
    } finally {
      this.saving = false;
    }
  }

  @Builder
  HeaderTrailing() {
    Button({ type: ButtonType.Capsule }) {
      Row({ space: 4 }) {
        if (this.saving) {
          LoadingProgress().width(14).height(14).color(this.palette().onPrimary)
        } else {
          SymbolGlyph($r('sys.symbol.checkmark'))
            .fontSize(14)
            .fontColor([this.palette().onPrimary])
        }
        Text(this.saving ? '应用中' : '应用')
          .fontSize(13)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.palette().onPrimary)
      }
      .padding({ left: 14, right: 14, top: 7, bottom: 7 })
    }
    .constraintSize({ minHeight: 36 })
    .backgroundColor(this.palette().primary)
    .onClick(() => {
      this.handleSaveAll();
    })
  }

  build() {
    Column() {
      SubPageHeader({
        title: '全局自定义规则',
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
          Column({ space: 10 }) {
            Text('跨订阅生效规则')
              .fontSize(15)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.palette().textPrimary)
              .width('100%')
            Text('这里添加的规则会自动前置注入到所有现有及新导入的配置中，订阅更新也不会被覆盖。策略名建议填 DIRECT、REJECT 或 MATCH（自动对齐该订阅的默认代理策略）。')
              .fontSize(12)
              .fontColor(this.palette().textSecondary)
              .width('100%')

            Row({ space: 8 }) {
              TextInput({ text: this.newRuleInput, placeholder: '如 DOMAIN-SUFFIX,github.com,MATCH' })
                .constraintSize({ minHeight: 42 })
                .layoutWeight(1)
                .fontSize(13)
                .fontColor(this.palette().textPrimary)
                .placeholderColor(this.palette().textSecondary)
                .backgroundColor(this.palette().chipBg)
                .borderRadius(DesignTokens.RADIUS_MD)
                .onChange((val: string) => {
                  this.newRuleInput = val;
                })

              Button('添加')
                .constraintSize({ minHeight: 42 })
                .fontSize(13)
                .fontColor(this.palette().onPrimary)
                .backgroundColor(this.palette().primary)
                .borderRadius(DesignTokens.RADIUS_MD)
                .onClick(() => {
                  this.addRule();
                })
            }
            .width('100%')

            Row({ space: 8 }) {
              Text('+ 域名直连')
                .fontSize(11)
                .fontColor(this.palette().primary)
                .backgroundColor(this.palette().chipBg)
                .borderRadius(DesignTokens.RADIUS_PILL)
                .padding({ left: 10, right: 10, top: 5, bottom: 5 })
                .onClick(() => {
                  this.newRuleInput = 'DOMAIN-SUFFIX,example.cn,DIRECT';
                })

              Text('+ 域名走默认代理')
                .fontSize(11)
                .fontColor(this.palette().primary)
                .backgroundColor(this.palette().chipBg)
                .borderRadius(DesignTokens.RADIUS_PILL)
                .padding({ left: 10, right: 10, top: 5, bottom: 5 })
                .onClick(() => {
                  this.newRuleInput = 'DOMAIN-SUFFIX,example.com,MATCH';
                })

              Text('+ IP 直连')
                .fontSize(11)
                .fontColor(this.palette().primary)
                .backgroundColor(this.palette().chipBg)
                .borderRadius(DesignTokens.RADIUS_PILL)
                .padding({ left: 10, right: 10, top: 5, bottom: 5 })
                .onClick(() => {
                  this.newRuleInput = 'IP-CIDR,192.168.0.0/16,DIRECT,no-resolve';
                })
            }
            .width('100%')

            if (this.rules.length === 0) {
              Text('暂无全局规则，点击上方输入框添加后点右上角「应用」')
                .fontSize(12)
                .fontColor(this.palette().textSecondary)
                .padding({ top: 6 })
                .width('100%')
            } else {
              Column({ space: 8 }) {
                ForEach(this.rules, (rule: string, idx: number) => {
                  Row({ space: 8 }) {
                    Text(rule)
                      .fontSize(12)
                      .fontColor(this.palette().textPrimary)
                      .layoutWeight(1)
                    Stack({ alignContent: Alignment.Center }) {
                      SymbolGlyph($r('sys.symbol.trash'))
                        .fontSize(16)
                        .fontColor([this.palette().danger])
                    }
                    .width(34)
                    .height(34)
                    .borderRadius(DesignTokens.RADIUS_PILL)
                    .onClick(() => {
                      this.removeRule(idx);
                    })
                  }
                  .width('100%')
                  .padding({ left: 12, right: 8, top: 7, bottom: 7 })
                  .borderRadius(DesignTokens.RADIUS_MD)
                  .backgroundColor(this.palette().chipBg)
                }, (rule: string) => rule)
              }
              .width('100%')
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
