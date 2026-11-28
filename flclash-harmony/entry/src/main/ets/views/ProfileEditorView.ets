import { formatErrorMessage, ProfileType } from 'proxy_core';
import { DesignTokens, SubPageHeader } from '../components/DesignComponents';
import { FlClashController } from '../service/FlClashController';
import { ThemePalette, ThemeService } from '../service/ThemeService';
import { formatDateTimeWithSeconds } from '../utils/FormatUtils';

interface DurationOption {
  label: string;
  ms: number;
}

const DURATION_OPTIONS: DurationOption[] = [
  { label: '6 小时', ms: 6 * 60 * 60 * 1000 },
  { label: '12 小时', ms: 12 * 60 * 60 * 1000 },
  { label: '24 小时', ms: 24 * 60 * 60 * 1000 },
  { label: '7 天', ms: 7 * 24 * 60 * 60 * 1000 }
];

@Component
export struct ProfileEditorView {
  @Prop profileId: string = '';
  onBack: () => void = () => {};

  @StorageProp('themeId') themeId: string = 'indigo';
  @StorageProp('isDark') isDark: boolean = false;
  @StorageProp('pureBlack') pureBlack: boolean = false;

  @State activeTab: number = 0;
  @State loading: boolean = true;
  @State saving: boolean = false;

  @State profileName: string = '';
  @State isUrlProfile: boolean = false;
  @State autoUpdate: boolean = true;
  @State autoUpdateDuration: number = 24 * 60 * 60 * 1000;
  @State lastUpdateDate: number = 0;
  @State fixTlsFingerprint: boolean = true;
  @State customRules: string[] = [];
  @State deletedRules: string[] = [];
  @State newRuleInput: string = '';
  @State yamlOverride: string = '';
  @State yamlText: string = '';

  private controller: FlClashController = FlClashController.get();

  aboutToAppear(): void {
    this.loadContent();
  }

  private async loadContent(): Promise<void> {
    this.loading = true;
    try {
      const detail = await this.controller.getProfileDetail(this.profileId);
      if (detail) {
        this.profileName = detail.name ?? '';
        this.isUrlProfile = detail.type === ProfileType.Url;
        this.autoUpdate = detail.autoUpdate;
        this.autoUpdateDuration = detail.autoUpdateDuration >= 30 * 60 * 1000
          ? detail.autoUpdateDuration
          : 24 * 60 * 60 * 1000;
        this.lastUpdateDate = detail.lastUpdateDate;
        this.fixTlsFingerprint = detail.fixTlsFingerprint;
        this.customRules = Array.isArray(detail.customRules) ? detail.customRules.slice() : [];
        this.deletedRules = [];
        this.yamlOverride = detail.yamlOverride ?? '';
      }
      this.yamlText = await this.controller.readProfileYaml(this.profileId);
    } catch (error) {
      this.toast(`读取失败: ${formatErrorMessage(error as Object, '')}`);
    } finally {
      this.loading = false;
    }
  }

  private palette(): ThemePalette {
    return ThemeService.getPalette(this.themeId, this.isDark, this.pureBlack);
  }

  private addRuleLine(): void {
    const rule = this.newRuleInput.trim();
    if (rule.length === 0) {
      this.toast('请输入规则内容');
      return;
    }
    if (!rule.includes(',')) {
      this.toast('规则格式需包含逗号，例如 DOMAIN-SUFFIX,example.com,DIRECT');
      return;
    }
    if (!this.customRules.includes(rule)) {
      this.customRules = [rule, ...this.customRules];
    }
    this.deletedRules = this.deletedRules.filter((r: string) => r !== rule);
    this.newRuleInput = '';
  }

  private removeRuleAt(idx: number): void {
    const target = this.customRules[idx];
    const next = this.customRules.slice();
    next.splice(idx, 1);
    this.customRules = next;
    if (target && !this.deletedRules.includes(target)) {
      this.deletedRules = [...this.deletedRules, target];
    }
  }

  private async handleSave(): Promise<void> {
    if (this.saving) {
      return;
    }
    this.saving = true;
    try {
      if (this.activeTab === 2) {
        await this.controller.saveProfileYaml(this.profileId, this.yamlText);
        this.toast('YAML 校验通过并已保存');
      } else {
        if (this.profileName.trim().length === 0) {
          this.toast('请输入配置名称');
          return;
        }
        await this.controller.saveProfileConfigAndRules(
          this.profileId,
          this.profileName.trim(),
          this.autoUpdate,
          this.autoUpdateDuration,
          this.fixTlsFingerprint,
          this.customRules,
          this.deletedRules,
          this.yamlOverride
        );
        this.deletedRules = [];
        this.yamlText = await this.controller.readProfileYaml(this.profileId);
        this.toast('规则与配置已校验保存');
      }
      this.onBack();
    } catch (error) {
      this.toast(`校验失败: ${formatErrorMessage(error as Object, '请检查语法')}`);
    } finally {
      this.saving = false;
    }
  }

  private toast(msg: string): void {
    try {
      this.getUIContext().getPromptAction().showToast({ message: msg, duration: 2400 });
    } catch (_) {
      // ignore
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
        Text(this.saving ? '校验中' : '保存')
          .fontSize(13)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.palette().onPrimary)
      }
      .padding({ left: 14, right: 14, top: 7, bottom: 7 })
    }
    .constraintSize({ minHeight: 36 })
    .backgroundColor(this.palette().primary)
    .onClick(() => {
      this.handleSave();
    })
  }

  @Builder
  TabChip(idx: number, label: string) {
    Text(label)
      .fontSize(13)
      .fontWeight(this.activeTab === idx ? FontWeight.Medium : FontWeight.Normal)
      .fontColor(this.activeTab === idx ? this.palette().onPrimary : this.palette().textSecondary)
      .backgroundColor(this.activeTab === idx ? this.palette().primary : this.palette().chipBg)
      .borderRadius(DesignTokens.RADIUS_PILL)
      .padding({ left: 14, right: 14, top: 7, bottom: 7 })
      .onClick(() => {
        if (idx === 2 && this.activeTab !== 2) {
          this.controller.readProfileYaml(this.profileId).then((txt: string) => {
            if (txt.length > 0) {
              this.yamlText = txt;
            }
          }).catch(() => {});
        }
        this.activeTab = idx;
      })
  }

  @Builder
  RulesOverrideTab() {
    Scroll() {
      Column({ space: 14 }) {
        Column({ space: 10 }) {
          Text('订阅专属附加规则')
            .fontSize(15)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.palette().textPrimary)
            .width('100%')
          Text('插入在规则最前方优先匹配；订阅更新后会自动保留并重新注入。')
            .fontSize(12)
            .fontColor(this.palette().textSecondary)
            .width('100%')

          Row({ space: 8 }) {
            TextInput({ text: this.newRuleInput, placeholder: '如 DOMAIN-SUFFIX,openai.com,PROXY' })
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
                this.addRuleLine();
              })
          }
          .width('100%')

          Row({ space: 8 }) {
            Text('域名直连')
              .fontSize(11)
              .fontColor(this.palette().primary)
              .backgroundColor(this.palette().chipBg)
              .borderRadius(DesignTokens.RADIUS_PILL)
              .padding({ left: 10, right: 10, top: 5, bottom: 5 })
              .onClick(() => {
                this.newRuleInput = 'DOMAIN-SUFFIX,example.cn,DIRECT';
              })

            Text('域名走代理')
              .fontSize(11)
              .fontColor(this.palette().primary)
              .backgroundColor(this.palette().chipBg)
              .borderRadius(DesignTokens.RADIUS_PILL)
              .padding({ left: 10, right: 10, top: 5, bottom: 5 })
              .onClick(() => {
                this.newRuleInput = 'DOMAIN-SUFFIX,example.com,PROXY';
              })

            Text('域名拦截')
              .fontSize(11)
              .fontColor(this.palette().danger)
              .backgroundColor(this.palette().chipBg)
              .borderRadius(DesignTokens.RADIUS_PILL)
              .padding({ left: 10, right: 10, top: 5, bottom: 5 })
              .onClick(() => {
                this.newRuleInput = 'DOMAIN-KEYWORD,adservice,REJECT';
              })
          }
          .width('100%')

          if (this.customRules.length === 0) {
            Text('暂无专属规则，可在上方添加或前往「工具 → 全局自定义规则」配置通用规则')
              .fontSize(12)
              .fontColor(this.palette().textSecondary)
              .padding({ top: 4, bottom: 2 })
              .width('100%')
          } else {
            Column({ space: 8 }) {
              ForEach(this.customRules, (rule: string, idx: number) => {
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
                    this.removeRuleAt(idx);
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

        Column({ space: 10 }) {
          Text('YAML 深度覆写片段')
            .fontSize(15)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.palette().textPrimary)
            .width('100%')
          Text('支持 + 前置/追加（如 +rules）、! 强制覆盖（如 dns!）；每次更新订阅均会自动重合并。')
            .fontSize(12)
            .fontColor(this.palette().textSecondary)
            .width('100%')

          TextArea({
            text: this.yamlOverride,
            placeholder: '例如:\n+rules:\n  - DOMAIN-SUFFIX,claude.ai,PROXY'
          })
            .width('100%')
            .constraintSize({ minHeight: 130 })
            .fontSize(12)
            .fontColor(this.palette().textPrimary)
            .placeholderColor(this.palette().textSecondary)
            .backgroundColor(this.palette().chipBg)
            .borderRadius(DesignTokens.RADIUS_MD)
            .padding(10)
            .onChange((val: string) => {
              this.yamlOverride = val;
            })
        }
        .width('100%')
        .padding(16)
        .borderRadius(DesignTokens.RADIUS_XL)
        .backgroundColor(this.palette().cardBg)
        .border({ width: 1, color: this.palette().divider })

        Row() {
          Column({ space: 2 }) {
            Text('自动修正 TLS 后量子指纹')
              .fontSize(14)
              .fontColor(this.palette().textPrimary)
            Text('为启用 TLS/Reality 的节点自动补全 chrome 指纹（兼容 ML-KEM）')
              .fontSize(11)
              .fontColor(this.palette().textSecondary)
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)

          Toggle({ type: ToggleType.Switch, isOn: this.fixTlsFingerprint })
            .selectedColor(this.palette().primary)
            .onChange((val: boolean) => {
              this.fixTlsFingerprint = val;
            })
        }
        .width('100%')
        .padding(16)
        .borderRadius(DesignTokens.RADIUS_XL)
        .backgroundColor(this.palette().cardBg)
        .border({ width: 1, color: this.palette().divider })
      }
      .width('100%')
      .constraintSize({ maxWidth: 680 })
      .padding({ left: 16, right: 16, top: 4, bottom: 24 })
    }
    .layoutWeight(1)
    .width('100%')
    .scrollBar(BarState.Off)
    .align(Alignment.Top)
  }

  @Builder
  AutoUpdateTab() {
    Scroll() {
      Column({ space: 14 }) {
        Column({ space: 8 }) {
          Text('配置名称')
            .fontSize(13)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.palette().textSecondary)
            .width('100%')

          TextInput({ text: this.profileName, placeholder: '输入配置名称' })
            .constraintSize({ minHeight: 44 })
            .fontSize(14)
            .fontColor(this.palette().textPrimary)
            .placeholderColor(this.palette().textSecondary)
            .backgroundColor(this.palette().chipBg)
            .borderRadius(DesignTokens.RADIUS_MD)
            .onChange((val: string) => {
              this.profileName = val;
            })

          if (this.lastUpdateDate > 0) {
            Text(`上次更新：${formatDateTimeWithSeconds(this.lastUpdateDate)}`)
              .fontSize(12)
              .fontColor(this.palette().textSecondary)
              .width('100%')
              .padding({ top: 4 })
          }
        }
        .width('100%')
        .padding(16)
        .borderRadius(DesignTokens.RADIUS_XL)
        .backgroundColor(this.palette().cardBg)
        .border({ width: 1, color: this.palette().divider })

        if (this.isUrlProfile) {
          Column({ space: 12 }) {
            Row() {
              Column({ space: 2 }) {
                Text('自动更新订阅')
                  .fontSize(15)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(this.palette().textPrimary)
                Text('应用启动或切回前台时，若超过设定间隔自动拉取并重注入规则')
                  .fontSize(12)
                  .fontColor(this.palette().textSecondary)
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)

              Toggle({ type: ToggleType.Switch, isOn: this.autoUpdate })
                .selectedColor(this.palette().primary)
                .onChange((val: boolean) => {
                  this.autoUpdate = val;
                })
            }
            .width('100%')

            if (this.autoUpdate) {
              Column({ space: 8 }) {
                Text('更新周期')
                  .fontSize(12)
                  .fontColor(this.palette().textSecondary)
                  .width('100%')
                Row({ space: 8 }) {
                  ForEach(DURATION_OPTIONS, (opt: DurationOption) => {
                    Text(opt.label)
                      .fontSize(12)
                      .fontWeight(this.autoUpdateDuration === opt.ms ? FontWeight.Medium : FontWeight.Normal)
                      .fontColor(this.autoUpdateDuration === opt.ms ? this.palette().onPrimary : this.palette().textPrimary)
                      .backgroundColor(this.autoUpdateDuration === opt.ms ? this.palette().primary : this.palette().chipBg)
                      .borderRadius(DesignTokens.RADIUS_PILL)
                      .padding({ left: 12, right: 12, top: 7, bottom: 7 })
                      .onClick(() => {
                        this.autoUpdateDuration = opt.ms;
                      })
                  }, (opt: DurationOption) => `${opt.ms}`)
                }
                .width('100%')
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
      }
      .width('100%')
      .constraintSize({ maxWidth: 680 })
      .padding({ left: 16, right: 16, top: 4, bottom: 24 })
    }
    .layoutWeight(1)
    .width('100%')
    .scrollBar(BarState.Off)
    .align(Alignment.Top)
  }

  build() {
    Column({ space: 10 }) {
      SubPageHeader({
        title: '配置与规则编辑',
        primaryColor: this.palette().primary,
        textPrimaryColor: this.palette().textPrimary,
        chipBgColor: this.palette().chipBg,
        onBack: this.onBack,
        trailing: () => {
          this.HeaderTrailing();
        }
      })

      Row({ space: 8 }) {
        this.TabChip(0, '规则与覆写')
        this.TabChip(1, '自动更新')
        this.TabChip(2, 'YAML 源码')
      }
      .width('100%')
      .padding({ left: 16, right: 16 })

      if (this.loading) {
        Column() {
          LoadingProgress().width(36).height(36).color(this.palette().primary)
        }
        .layoutWeight(1)
        .width('100%')
        .justifyContent(FlexAlign.Center)
      } else if (this.activeTab === 0) {
        this.RulesOverrideTab()
      } else if (this.activeTab === 1) {
        this.AutoUpdateTab()
      } else {
        TextArea({ text: this.yamlText })
          .layoutWeight(1)
          .width('100%')
          .fontSize(12)
          .fontColor(this.palette().textPrimary)
          .backgroundColor(this.palette().cardBg)
          .borderRadius(DesignTokens.RADIUS_LG)
          .border({ width: 1, color: this.palette().divider })
          .padding(12)
          .margin({ left: 16, right: 16, bottom: 16 })
          .onChange((val: string) => {
            this.yamlText = val;
          })
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.palette().pageBg)
  }
}
