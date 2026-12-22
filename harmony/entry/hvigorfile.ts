import { hvigor } from '@ohos/hvigor';
import { hapTasks } from '@ohos/hvigor-ohos-plugin';
import { copyFileSync } from 'node:fs';
import { join } from 'node:path';

hvigor.afterNodeEvaluate(node => {
  if (node.getNodeName() !== 'entry') return;
  node.getTaskByName('default@CompileResource')?.afterRun(() => {
    // The SDK scales launcher layers during resource compilation.
    const dir = node.getNodePath();
    const media = 'resources/base/media';
    for (const layer of ['foreground.png', 'background.png']) {
      copyFileSync(join(dir, '../AppScope', media, layer),
        join(dir, 'build/default/intermediates/res/default', media, layer));
    }
  });
});

export default { system: hapTasks, plugins: [] };
