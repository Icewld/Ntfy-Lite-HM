import { SettingsStore, NtfySettings } from '../model/Settings';
import { NtfyConnection, ConnStatus } from '../service/NtfyConnection';
import { KeepAlive } from '../service/KeepAlive';
import { NtfyMessage } from '../model/NtfyMessage';

@Entry
@Component
struct Index {
  @State server: string = '';
  @State token: string = '';
  @State topics: string = '';
  @State enabledOn: boolean = false;
  @State statusRes: Resource = $r('app.string.status_disabled');
  @State recent: NtfyMessage[] = [];

  aboutToAppear(): void {
    const ctx = this.getUIContext().getHostContext();
    if (!ctx) {
      return;
    }
    SettingsStore.load(ctx).then((s: NtfySettings) => {
      this.server = s.server;
      this.token = s.token;
      this.topics = s.topics;
      this.enabledOn = s.enabled;
    }).catch(() => {
    });
    const conn: NtfyConnection = NtfyConnection.get();
    conn.onStatus = (st: ConnStatus) => {
      this.statusRes = Index.statusResFor(st);
    };
    conn.onMessage = (m: NtfyMessage) => {
      this.recent = [m].concat(this.recent).slice(0, 50);
    };
    this.statusRes = Index.statusResFor(conn.getStatus());
    this.recent = conn.getRecent();
  }

  private static statusResFor(st: ConnStatus): Resource {
    switch (st) {
      case ConnStatus.CONNECTED:
        return $r('app.string.status_connected');
      case ConnStatus.CONNECTING:
        return $r('app.string.status_connecting');
      case ConnStatus.RECONNECTING:
        return $r('app.string.status_reconnecting');
      case ConnStatus.ERROR_AUTH:
        return $r('app.string.status_error_auth');
      case ConnStatus.ERROR_SERVER:
        return $r('app.string.status_error_server');
      default:
        return $r('app.string.status_disabled');
    }
  }

  private save(): void {
    const ctx = this.getUIContext().getHostContext();
    if (!ctx) {
      return;
    }
    const s: NtfySettings = {
      server: this.server.trim(),
      token: this.token.trim(),
      topics: this.topics.trim(),
      enabled: this.enabledOn
    };
    SettingsStore.save(ctx, s).then(() => {
      const conn: NtfyConnection = NtfyConnection.get();
      conn.stop();
      if (s.enabled && s.server.length > 0 && s.topics.length > 0) {
        KeepAlive.start(ctx).catch(() => {
        });
        conn.start(ctx, s).catch(() => {
        });
      }
    }).catch(() => {
    });
  }

  build() {
    Column() {
      Text($r('app.string.settings_title'))
        .fontSize(22)
        .fontWeight(FontWeight.Bold)
        .margin({ top: 24, bottom: 16 })
      TextInput({ text: this.server, placeholder: $r('app.string.server_hint') })
        .onChange((v: string) => {
          this.server = v;
        })
        .margin({ bottom: 8 })
      TextInput({ text: this.token, placeholder: $r('app.string.token_hint') })
        .onChange((v: string) => {
          this.token = v;
        })
        .margin({ bottom: 8 })
      TextInput({ text: this.topics, placeholder: $r('app.string.topics_hint') })
        .onChange((v: string) => {
          this.topics = v;
        })
        .margin({ bottom: 8 })
      Row() {
        Text($r('app.string.enable_label'))
          .fontSize(16)
        Blank()
        Toggle({ type: ToggleType.Switch, isOn: this.enabledOn })
          .onChange((isOn: boolean) => {
            this.enabledOn = isOn;
          })
      }
      .width('100%')
      .margin({ bottom: 12 })
      Button($r('app.string.save_button'))
        .width('100%')
        .onClick(() => {
          this.save();
        })
      Text(this.statusRes)
        .fontSize(14)
        .fontColor('#666666')
        .margin({ top: 12 })
      Text($r('app.string.recent_title'))
        .fontSize(18)
        .fontWeight(FontWeight.Bold)
        .margin({ top: 20, bottom: 8 })
        .alignSelf(ItemAlign.Start)
      if (this.recent.length === 0) {
        Text($r('app.string.no_messages'))
          .fontSize(14)
          .fontColor('#999999')
      } else {
        List({ space: 8 }) {
          ForEach(this.recent, (m: NtfyMessage) => {
            ListItem() {
              Column() {
                Text(m.title.length > 0 ? m.title : m.topic)
                  .fontSize(15)
                  .fontWeight(FontWeight.Medium)
                  .alignSelf(ItemAlign.Start)
                Text(m.message)
                  .fontSize(13)
                  .fontColor('#555555')
                  .alignSelf(ItemAlign.Start)
              }
              .width('100%')
              .padding(10)
              .borderRadius(8)
              .backgroundColor('#F5F5F5')
              .alignItems(HorizontalAlign.Start)
            }
          }, (m: NtfyMessage) => m.id)
        }
        .width('100%')
        .layoutWeight(1)
      }
    }
    .width('100%')
    .height('100%')
    .padding({ left: 16, right: 16 })
    .alignItems(HorizontalAlign.Start)
  }
}