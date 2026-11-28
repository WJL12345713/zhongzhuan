const widgetStorage = new LocalStorage();

@Entry(widgetStorage)
@Component
struct WidgetCard {
  @LocalStorageProp('vpnRunning') vpnRunning: boolean = false;
  @LocalStorageProp('profileName') profileName: string = '未选择配置';
  @LocalStorageProp('modeLabel') modeLabel: string = '规则';
  @LocalStorageProp('speedUp') speedUp: string = '0 B/s';
  @LocalStorageProp('speedDown') speedDown: string = '0 B/s';
  @LocalStorageProp('totalTraffic') totalTraffic: string = '0 B';
  @LocalStorageProp('themeColor') themeColor: string = '#6750A4';

  build() {
    Column() {
      Row({ space: 6 }) {
        Row({ space: 5 }) {
          Circle({ width: 7, height: 7 })
            .fill(this.vpnRunning ? '#10B981' : '#94A3B8')
          Text(this.vpnRunning ? '已连接' : '未连接')
            .fontSize(12)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('sys.color.ohos_id_color_text_primary'))
        }

        Text(this.modeLabel)
          .fontSize(10)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.themeColor)
          .padding({ left: 6, right: 6, top: 2, bottom: 2 })
          .borderRadius(999)
          .backgroundColor('#1A6750A4')

        Blank()

        Button(this.vpnRunning ? '断开' : '连接', { type: ButtonType.Capsule, stateEffect: true })
          .height(26)
          .fontSize(11)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.vpnRunning ? '#DC2626' : '#FFFFFF')
          .backgroundColor(this.vpnRunning ? '#1ADC2626' : this.themeColor)
          .padding({ left: 10, right: 10 })
          .onClick(() => {
            postCardAction(this, {
              action: 'router',
              abilityName: 'EntryAbility',
              params: {
                widgetAction: 'toggleVpn'
              }
            });
          })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      Text(this.profileName)
        .fontSize(14)
        .fontWeight(FontWeight.Bold)
        .fontColor($r('sys.color.ohos_id_color_text_primary'))
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .width('100%')
        .margin({ top: 10 })

      Blank()

      Row({ space: 8 }) {
        Text(`↓ ${this.speedDown}`)
          .fontSize(11)
          .fontColor($r('sys.color.ohos_id_color_text_secondary'))
          .maxLines(1)
        Text(`↑ ${this.speedUp}`)
          .fontSize(11)
          .fontColor($r('sys.color.ohos_id_color_text_secondary'))
          .maxLines(1)
        Blank()
        Text(this.totalTraffic)
          .fontSize(11)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('sys.color.ohos_id_color_text_secondary'))
          .maxLines(1)
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
    .height('100%')
    .padding(14)
    .backgroundColor($r('sys.color.ohos_id_color_card_bg'))
    .onClick(() => {
      postCardAction(this, {
        action: 'router',
        abilityName: 'EntryAbility',
        params: {
          widgetAction: 'openHome'
        }
      });
    })
  }
}
