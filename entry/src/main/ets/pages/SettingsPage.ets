import { router } from '@kit.ArkUI';
import { ConfigurationConstant } from '@kit.AbilityKit';
import { common } from '@kit.AbilityKit';
import { bundleManager } from '@kit.AbilityKit';
import { i18n } from '@kit.LocalizationKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { NtfyHub } from '../service/NtfyHub';
import {
  SettingsStore, NtfyServerConfig, AppPrefs, newId, hostOf,
  LANG_SYSTEM, LANG_ZH, LANG_EN, THEME_SYSTEM, THEME_LIGHT, THEME_DARK
} from '../model/Settings';

const TAG: string = 'SettingsPage';
const DOMAIN: number = 0x0001;
const REPO_URL: string = 'https://github.com/Icewld/Ntfy-Lite-HM';
const ISSUES_URL: string = REPO_URL + '/issues';
const RELEASES_URL: string = REPO_URL + '/releases';
const LICENSE_URL: string = 'https://www.apache.org/licenses/LICENSE-2.0';
// Fallback only: the About page shows the version actually installed
// (see installedVersion below), so this constant can never go stale on screen.
const APP_VERSION: string = '1.2.1';

// Read versionName from the installed bundle so Settings → About always
// matches AppScope/app.json5; fall back to the constant if unavailable.
function installedVersion(): string {
  try {
    return bundleManager.getBundleInfoForSelfSync(
      bundleManager.BundleFlag.GET_BUNDLE_INFO_DEFAULT).versionName;
  } catch (e) {
    return APP_VERSION;
  }
}

// By-reference @Builder params: ArkTS requires an explicit interface.
interface ChipParams {
  label: ResourceStr;
  selected: boolean;
  onTap: () => void;
}

// Settings: manage ntfy servers (multiple), language and theme.
@Entry
@Component
struct SettingsPage {
  @State servers: NtfyServerConfig[] = [];
  @State language: string = LANG_SYSTEM;
  @State theme: string = THEME_SYSTEM;
  // Last known app preferences; setLanguage/setTheme mutate it synchronously to
  // avoid stale read-modify-write races against the async preferences store.
  private prefsCache: AppPrefs | undefined = undefined;
  // '' = editor closed, 'new' = adding, otherwise the edited server id
  @State editingId: string = '';
  @State fName: string = '';
  @State fServer: string = '';
  @State fToken: string = '';
  @State fTopics: string = '';

  onPageShow(): void {
    this.reload();
    this.applyTheme();
  }

  private reload(): void {
    const hub: NtfyHub = NtfyHub.get();
    this.servers = hub.getServers().slice();
    const ctx = this.getUIContext().getHostContext();
    if (!ctx) {
      return;
    }
    SettingsStore.loadPrefs(ctx).then((p: AppPrefs) => {
      this.language = p.language;
      this.theme = p.theme;
      this.prefsCache = p;
    }).catch(() => {
    });
  }

  private hostCtx(): common.Context | undefined {
    return this.getUIContext().getHostContext();
  }

  private openUrl(url: string): void {
    const ctx = this.hostCtx();
    if (!ctx) {
      return;
    }
    try {
      (ctx as common.UIAbilityContext).openLink(url);
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'openLink failed: %{public}s', url);
    }
  }

  @Builder
  aboutLink(label: ResourceStr, value: string, url: string) {
    Row() {
      Text(label)
        .fontSize(14)
        .fontColor($r('app.color.text_secondary'))
      Blank()
      Text(value)
        .fontSize(14)
        .fontColor($r('app.color.text_secondary'))
    }
    .width('100%')
    .padding(12)
    .borderRadius(12)
    .backgroundColor($r('app.color.card_bg'))
    .margin({ bottom: 8 })
    .onClick(() => {
      this.openUrl(url);
    })
  }

  @Builder
  aboutPrivacy() {
    Column() {
      Text($r('app.string.about_privacy'))
        .fontSize(14)
        .fontColor($r('app.color.text_secondary'))
      Text($r('app.string.about_privacy_hint'))
        .fontSize(12)
        .fontColor($r('app.color.text_secondary'))
        .margin({ top: 4 })
    }
    .width('100%')
    .padding(12)
    .borderRadius(12)
    .backgroundColor($r('app.color.card_bg'))
    .alignItems(HorizontalAlign.Start)
  }

  private applyTheme(): void {
    const ctx = this.hostCtx();
    if (!ctx) {
      return;
    }
    SettingsStore.loadPrefs(ctx).then((p: AppPrefs) => {
      ctx.getApplicationContext().setColorMode(SettingsPage.colorModeFor(p.theme));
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

  private openEditor(cfg: NtfyServerConfig | undefined): void {
    if (cfg === undefined) {
      this.editingId = 'new';
      this.fName = '';
      this.fServer = '';
      this.fToken = '';
      this.fTopics = '';
    } else {
      this.editingId = cfg.id;
      this.fName = cfg.name;
      this.fServer = cfg.server;
      this.fToken = cfg.token;
      this.fTopics = cfg.topics;
    }
  }

  private saveEditor(): void {
    const ctx = this.hostCtx();
    if (!ctx) {
      return;
    }
    const server: string = this.fServer.trim();
    const topics: string = this.fTopics.trim();
    if (server.length === 0 || topics.length === 0) {
      this.getUIContext().getPromptAction().showToast({
        message: server.length === 0 ? $r('app.string.need_url') : $r('app.string.need_topics')
      });
      return;
    }
    const name: string = this.fName.trim().length > 0 ? this.fName.trim() : hostOf(server);
    const hub: NtfyHub = NtfyHub.get();
    if (this.editingId === 'new') {
      const cfg: NtfyServerConfig = {
        id: newId(),
        name: name,
        server: server,
        token: this.fToken.trim(),
        topics: topics,
        enabled: true,
        lastTime: 0
      };
      hub.addServer(ctx, cfg).catch(() => {
      });
    } else {
      const cfg: NtfyServerConfig = {
        id: this.editingId,
        name: name,
        server: server,
        token: this.fToken.trim(),
        topics: topics,
        enabled: true,
        lastTime: 0
      };
      hub.updateServer(ctx, this.editingId, cfg).catch(() => {
      });
    }
    this.editingId = '';
    this.reload();
  }

  private confirmRemove(cfg: NtfyServerConfig): void {
    const ctx = this.hostCtx();
    if (!ctx) {
      return;
    }
    this.getUIContext().getPromptAction().showDialog({
      title: $r('app.string.delete_server_title'),
      message: $r('app.string.delete_server_msg'),
      buttons: [
        { text: $r('app.string.cancel'), color: $r('app.color.text_secondary') },
        { text: $r('app.string.delete'), color: $r('app.color.danger') }
      ]
    }).then((res) => {
      if (res.index === 1) {
        NtfyHub.get().removeServer(ctx, cfg.id).catch(() => {
        });
        this.reload();
      }
    }).catch(() => {
    });
  }

  private setLanguage(v: string): void {
    this.language = v;
    const ctx = this.hostCtx();
    if (ctx) {
      // Mutate the page-held cache synchronously: an async loadPrefs here can
      // return a stale object and clobber a concurrent write (observed on device).
      const p: AppPrefs = this.prefsCache ?? { language: LANG_SYSTEM, theme: THEME_SYSTEM };
      p.language = v;
      this.prefsCache = p;
      SettingsStore.savePrefs(ctx, p).catch(() => {
      });
    }
    // The i18n "follow system" sentinel is 'default' (see @ohos.i18n.d.ts:
    // "If the preferred language is set to default, the application's language
    // will be the same as the system language"). 'system' is not a valid
    // language tag: it throws 890001, and since this runs synchronously inside
    // a chip onClick the throw used to crash the whole page.
    try {
      if (v === LANG_ZH) {
        i18n.System.setAppPreferredLanguage('zh-Hans');
      } else if (v === LANG_EN) {
        i18n.System.setAppPreferredLanguage('en-Latn');
      } else {
        i18n.System.setAppPreferredLanguage('default');
      }
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'setAppPreferredLanguage failed: %{public}s',
        (e as Error).message);
    }
  }

  private setTheme(v: string): void {
    this.theme = v;
    const ctx = this.hostCtx();
    if (ctx) {
      const p: AppPrefs = this.prefsCache ?? { language: LANG_SYSTEM, theme: THEME_SYSTEM };
      p.theme = v;
      this.prefsCache = p;
      SettingsStore.savePrefs(ctx, p).catch(() => {
      });
    }
    const appCtx = ctx !== undefined ? ctx.getApplicationContext() : undefined;
    if (appCtx !== undefined) {
      appCtx.setColorMode(SettingsPage.colorModeFor(v));
    }
  }

  @Builder
  chip(p: ChipParams) {
    Text(p.label)
      .fontSize(13)
      .fontColor(p.selected ? $r('app.color.accent_text') : $r('app.color.text_secondary'))
      .backgroundColor(p.selected ? $r('app.color.accent') : $r('app.color.card_bg'))
      .borderRadius(14)
      .padding({ left: 12, right: 12, top: 6, bottom: 6 })
      .margin({ right: 8 })
      .onClick(() => {
        p.onTap();
      })
  }

  @Builder
  sectionHeader(title: ResourceStr) {
    Text(title)
      .fontSize(13)
      .fontColor($r('app.color.text_tertiary'))
      .margin({ top: 20, bottom: 8 })
      .alignSelf(ItemAlign.Start)
  }

  build() {
    Column() {
      Row() {
        Text('‹')
          .fontSize(26)
          .fontColor($r('app.color.text_primary'))
          .padding({ right: 12 })
          .onClick(() => {
            router.back();
          })
        Text($r('app.string.settings'))
          .fontSize(20)
          .fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.text_primary'))
        Blank()
      }
      .width('100%')
      .padding({ top: 16, bottom: 12 })

      Scroll() {
        Column() {
          this.sectionHeader($r('app.string.sec_servers'))

          ForEach(this.servers, (cfg: NtfyServerConfig) => {
            Column() {
              Row() {
                Column() {
                  Text(cfg.name)
                    .fontSize(15)
                    .fontWeight(FontWeight.Medium)
                    .fontColor($r('app.color.text_primary'))
                    .alignSelf(ItemAlign.Start)
                  Text(cfg.server + ' · ' + cfg.topics)
                    .fontSize(12)
                    .fontColor($r('app.color.text_secondary'))
                    .margin({ top: 2 })
                    .alignSelf(ItemAlign.Start)
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                }
                .layoutWeight(1)
                .alignItems(HorizontalAlign.Start)
                Toggle({ type: ToggleType.Switch, isOn: cfg.enabled })
                  .onChange((on: boolean) => {
                    const ctx = this.hostCtx();
                    if (ctx) {
                      NtfyHub.get().setEnabled(ctx, cfg.id, on).catch(() => {
                      });
                      this.reload();
                    }
                  })
              }
              .width('100%')
              Row() {
                Text($r('app.string.edit_server'))
                  .fontSize(13)
                  .fontColor($r('app.color.accent'))
                  .onClick(() => {
                    this.openEditor(cfg);
                  })
                Blank()
                Text($r('app.string.delete'))
                  .fontSize(13)
                  .fontColor($r('app.color.danger'))
                  .onClick(() => {
                    this.confirmRemove(cfg);
                  })
              }
              .width('100%')
              .margin({ top: 10 })
            }
            .width('100%')
            .padding(12)
            .borderRadius(12)
            .backgroundColor($r('app.color.card_bg'))
            .margin({ bottom: 8 })
            .alignItems(HorizontalAlign.Start)
          }, (cfg: NtfyServerConfig) => cfg.id)

          if (this.editingId !== '') {
            Column() {
              Text(this.editingId === 'new' ? $r('app.string.add_server') : $r('app.string.edit_server'))
                .fontSize(15)
                .fontWeight(FontWeight.Medium)
                .fontColor($r('app.color.text_primary'))
                .margin({ bottom: 10 })
                .alignSelf(ItemAlign.Start)
              TextInput({ text: this.fName, placeholder: $r('app.string.srv_name_hint') })
                .onChange((v: string) => {
                  this.fName = v;
                })
                .margin({ bottom: 8 })
              TextInput({ text: this.fServer, placeholder: $r('app.string.srv_url_hint') })
                .onChange((v: string) => {
                  this.fServer = v;
                })
                .margin({ bottom: 8 })
              TextInput({ text: this.fToken, placeholder: $r('app.string.srv_token_hint') })
                .onChange((v: string) => {
                  this.fToken = v;
                })
                .margin({ bottom: 8 })
              TextInput({ text: this.fTopics, placeholder: $r('app.string.srv_topics_hint') })
                .onChange((v: string) => {
                  this.fTopics = v;
                })
                .margin({ bottom: 12 })
              Row() {
                Button($r('app.string.cancel'))
                  .fontSize(14)
                  .backgroundColor($r('app.color.card_bg'))
                  .fontColor($r('app.color.text_secondary'))
                  .onClick(() => {
                    this.editingId = '';
                  })
                Blank()
                Button($r('app.string.save'))
                  .fontSize(14)
                  .backgroundColor($r('app.color.accent'))
                  .fontColor($r('app.color.accent_text'))
                  .onClick(() => {
                    this.saveEditor();
                  })
              }
              .width('100%')
            }
            .width('100%')
            .padding(12)
            .borderRadius(12)
            .backgroundColor($r('app.color.card_bg'))
            .margin({ bottom: 8 })
            .alignItems(HorizontalAlign.Start)
          } else {
            Button($r('app.string.add_server'))
              .width('100%')
              .fontSize(14)
              .backgroundColor($r('app.color.accent'))
              .fontColor($r('app.color.accent_text'))
              .onClick(() => {
                this.openEditor(undefined);
              })
          }

          this.sectionHeader($r('app.string.sec_general'))

          Column() {
            Text($r('app.string.language'))
              .fontSize(15)
              .fontColor($r('app.color.text_primary'))
              .margin({ bottom: 8 })
              .alignSelf(ItemAlign.Start)
            Row() {
              this.chip({
                label: $r('app.string.lang_system'),
                selected: this.language === LANG_SYSTEM,
                onTap: () => {
                  this.setLanguage(LANG_SYSTEM);
                }
              })
              this.chip({
                label: $r('app.string.lang_zh'),
                selected: this.language === LANG_ZH,
                onTap: () => {
                  this.setLanguage(LANG_ZH);
                }
              })
              this.chip({
                label: $r('app.string.lang_en'),
                selected: this.language === LANG_EN,
                onTap: () => {
                  this.setLanguage(LANG_EN);
                }
              })
            }
            .width('100%')
          }
          .width('100%')
          .padding(12)
          .borderRadius(12)
          .backgroundColor($r('app.color.card_bg'))
          .margin({ bottom: 8 })
          .alignItems(HorizontalAlign.Start)

          Column() {
            Text($r('app.string.theme'))
              .fontSize(15)
              .fontColor($r('app.color.text_primary'))
              .margin({ bottom: 8 })
              .alignSelf(ItemAlign.Start)
            Row() {
              this.chip({
                label: $r('app.string.theme_system'),
                selected: this.theme === THEME_SYSTEM,
                onTap: () => {
                  this.setTheme(THEME_SYSTEM);
                }
              })
              this.chip({
                label: $r('app.string.theme_light'),
                selected: this.theme === THEME_LIGHT,
                onTap: () => {
                  this.setTheme(THEME_LIGHT);
                }
              })
              this.chip({
                label: $r('app.string.theme_dark'),
                selected: this.theme === THEME_DARK,
                onTap: () => {
                  this.setTheme(THEME_DARK);
                }
              })
            }
            .width('100%')
          }
          .width('100%')
          .padding(12)
          .borderRadius(12)
          .backgroundColor($r('app.color.card_bg'))
          .margin({ bottom: 8 })
          .alignItems(HorizontalAlign.Start)

          this.sectionHeader($r('app.string.sec_about'))

          this.aboutLink($r('app.string.about_repo'), 'github.com/Icewld/Ntfy-Lite-HM', REPO_URL)
          this.aboutLink($r('app.string.about_license'), 'Apache-2.0', LICENSE_URL)
          this.aboutLink($r('app.string.about_issues'), 'GitHub Issues', ISSUES_URL)
          this.aboutLink($r('app.string.about_releases'), 'GitHub Releases', RELEASES_URL)

          Row() {
            Text($r('app.string.about_version'))
              .fontSize(14)
              .fontColor($r('app.color.text_secondary'))
            Blank()
            Text(installedVersion())
              .fontSize(14)
              .fontColor($r('app.color.text_secondary'))
          }
          .width('100%')
          .padding(12)
          .borderRadius(12)
          .backgroundColor($r('app.color.card_bg'))

          this.aboutPrivacy()
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)
        // Scroll centers its child when the child is shorter than the
        // viewport; without a min height the whole settings content floats
        // in the middle of the screen (big empty block above 服务器).
        .constraintSize({ minHeight: '100%' })
      }
      .width('100%')
      .layoutWeight(1)
      .scrollBar(BarState.Off)
    }
    .width('100%')
    .height('100%')
    .padding({ left: 16, right: 16 })
    .backgroundColor($r('app.color.page_bg'))
    .alignItems(HorizontalAlign.Start)
  }
}
