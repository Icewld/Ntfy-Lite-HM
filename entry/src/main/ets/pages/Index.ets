import { router } from '@kit.ArkUI';
import { ConfigurationConstant } from '@kit.AbilityKit';
import { NtfyMessage } from '../model/NtfyMessage';
import { MessageStore } from '../model/MessageStore';
import { NtfyHub } from '../service/NtfyHub';
import { ConnStatus } from '../model/ConnStatus';
import { SettingsStore, AppPrefs, THEME_LIGHT, THEME_DARK } from '../model/Settings';

function fmtTime(t: number): string {
  if (t <= 0) {
    return '';
  }
  const d: Date = new Date(t * 1000);
  const p = (n: number): string => (n < 10 ? '0' + n : '' + n);
  return p(d.getMonth() + 1) + '-' + p(d.getDate()) + ' ' + p(d.getHours()) + ':' + p(d.getMinutes());
}

// Main screen: the received-message history (persisted), with per-message
// delete and clear-all. Server configuration lives on the settings page.
@Entry
@Component
struct Index {
  @State messages: NtfyMessage[] = [];
  @State statusRes: Resource = $r('app.string.status_disabled');

  onPageShow(): void {
    this.messages = MessageStore.all().slice();
    MessageStore.onListChange = () => {
      this.messages = MessageStore.all().slice();
    };
    const hub: NtfyHub = NtfyHub.get();
    hub.onAggregate = (s: ConnStatus) => {
      this.statusRes = Index.statusResFor(s);
    };
    this.statusRes = Index.statusResFor(hub.aggregate());
    this.applyTheme();
  }

  private applyTheme(): void {
    const ctx = this.getUIContext().getHostContext();
    if (!ctx) {
      return;
    }
    SettingsStore.loadPrefs(ctx).then((p: AppPrefs) => {
      ctx.getApplicationContext().setColorMode(Index.colorModeFor(p.theme));
    }).catch(() => {
    });
  }

  private static colorModeFor(theme: string): ConfigurationConstant.ColorMode {
    if (theme === THEME_LIGHT) {
      return ConfigurationConstant.ColorMode.COLOR_MODE_LIGHT;
    }
    if (theme === THEME_DARK) {
      return ConfigurationConstant.ColorMode.COLOR_MODE_DARK;
    }
    return ConfigurationConstant.ColorMode.COLOR_MODE_NOT_SET;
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

  private clearAll(): void {
    this.getUIContext().getPromptAction().showDialog({
      title: $r('app.string.clear_confirm_title'),
      message: $r('app.string.clear_confirm_msg'),
      buttons: [
        { text: $r('app.string.cancel'), color: $r('app.color.text_secondary') },
        { text: $r('app.string.ok'), color: $r('app.color.accent') }
      ]
    }).then((res) => {
      if (res.index === 1) {
        // Advance the since cursors first, otherwise a reconnect replays the
        // just-cleared messages back into the list.
        NtfyHub.get().bumpSinceAll();
        MessageStore.clear();
      }
    }).catch(() => {
    });
  }

  build() {
    Column() {
      Row() {
        Text($r('app.string.app_title'))
          .fontSize(20)
          .fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.text_primary'))
        Blank()
        Text($r('app.string.clear_all'))
          .fontSize(14)
          .fontColor($r('app.color.accent'))
          .onClick(() => {
            this.clearAll();
          })
        Text($r('app.string.settings'))
          .fontSize(14)
          .fontColor($r('app.color.accent'))
          .margin({ left: 16 })
          .onClick(() => {
            router.pushUrl({ url: 'pages/SettingsPage' }).catch(() => {
            });
          })
      }
      .width('100%')
      .padding({ top: 16, bottom: 12 })

      if (this.messages.length === 0) {
        Column() {
          Text($r('app.string.msg_empty'))
            .fontSize(16)
            .fontColor($r('app.color.text_secondary'))
          Text($r('app.string.msg_empty_hint'))
            .fontSize(13)
            .fontColor($r('app.color.text_tertiary'))
            .margin({ top: 6 })
        }
        .width('100%')
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
      } else {
        List({ space: 8 }) {
          ForEach(this.messages, (m: NtfyMessage) => {
            ListItem() {
              Column() {
                Row() {
                  Text(m.title.length > 0 ? m.title : m.topic)
                    .fontSize(15)
                    .fontWeight(FontWeight.Medium)
                    .fontColor($r('app.color.text_primary'))
                    .layoutWeight(1)
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                  Text(m.server)
                    .fontSize(11)
                    .fontColor($r('app.color.text_tertiary'))
                    .margin({ left: 8 })
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                }
                .width('100%')
                if (m.message.length > 0) {
                  Text(m.message)
                    .fontSize(13)
                    .fontColor($r('app.color.text_secondary'))
                    .margin({ top: 4 })
                    .maxLines(6)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                }
                Row() {
                  Text(fmtTime(m.time))
                    .fontSize(11)
                    .fontColor($r('app.color.text_tertiary'))
                  Blank()
                  Text($r('app.string.delete'))
                    .fontSize(12)
                    .fontColor($r('app.color.danger'))
                    .onClick(() => {
                      MessageStore.remove(m);
                    })
                }
                .width('100%')
                .margin({ top: 8 })
              }
              .width('100%')
              .padding(12)
              .borderRadius(12)
              .backgroundColor($r('app.color.card_bg'))
              .alignItems(HorizontalAlign.Start)
            }
          }, (m: NtfyMessage) => m.server + '|' + m.id)
        }
        .width('100%')
        .layoutWeight(1)
      }

      Text(this.statusRes)
        .fontSize(12)
        .fontColor($r('app.color.text_tertiary'))
        .margin({ top: 8, bottom: 12 })
    }
    .width('100%')
    .height('100%')
    .padding({ left: 16, right: 16 })
    .backgroundColor($r('app.color.page_bg'))
    .alignItems(HorizontalAlign.Start)
  }
}
