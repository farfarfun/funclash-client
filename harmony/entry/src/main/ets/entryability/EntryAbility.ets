import { UIAbility } from '@kit.AbilityKit';
import { window } from '@kit.ArkUI';

export default class EntryAbility extends UIAbility {
  async onWindowStageCreate(stage: window.WindowStage): Promise<void> {
    try {
      await stage.loadContent('pages/Index');
    } catch {
      console.error('FunClash failed to load the connection page');
      try {
        await this.context.terminateSelf();
      } catch {
        console.error('FunClash failed to close the ability');
      }
    }
  }
}
