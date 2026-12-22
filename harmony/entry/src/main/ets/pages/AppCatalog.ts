export class AppChoice {
  id: string;
  title: string;

  constructor(id: string, title: string = '') {
    this.id = id;
    this.title = title;
  }
}

const common: AppChoice[] = [
  new AppChoice('com.huawei.hmos.browser', '华为浏览器 · Huawei Browser'),
  new AppChoice('com.tencent.wechat', '微信 · WeChat'),
  new AppChoice('com.tencent.mqq', 'QQ'),
  new AppChoice('com.tencent.wework.hmos', '企业微信 · WeCom'),
  new AppChoice('com.ss.feishu', '飞书 · Feishu'),
  new AppChoice('cn.wps.mobileoffice.hap', 'WPS Office'),
  new AppChoice('com.alipay.mobile.client', '支付宝 · Alipay'),
  new AppChoice('com.taobao.taobao4hmos', '淘宝 · Taobao'),
  new AppChoice('com.jd.hm.mall', '京东 · JD'),
  new AppChoice('com.sankuai.hmeituan', '美团 · Meituan'),
  new AppChoice('com.amap.hmapp', '高德地图 · Amap'),
  new AppChoice('com.baidu.hmmap', '百度地图 · Baidu Maps'),
  new AppChoice('com.baidu.baiduapp', '百度 · Baidu'),
  new AppChoice('com.uc.mobile', 'UC 浏览器 · UC Browser'),
  new AppChoice('com.xingin.xhs_hos', '小红书 · RedNote'),
  new AppChoice('com.sina.weibo.stage', '微博 · Weibo'),
  new AppChoice('com.zhihu.hmos', '知乎 · Zhihu'),
  new AppChoice('yylx.danmaku.bili', '哔哩哔哩 · Bilibili'),
  new AppChoice('com.ss.hm.ugc.aweme', '抖音 · Douyin'),
  new AppChoice('com.kuaishou.hmapp', '快手 · Kuaishou'),
  new AppChoice('com.tencent.videohm', '腾讯视频 · Tencent Video'),
  new AppChoice('com.qiyi.video.hmy', '爱奇艺 · iQIYI'),
  new AppChoice('com.tencent.hm.qqmusic', 'QQ 音乐 · QQ Music'),
  new AppChoice('com.huawei.hmsapp.music', '华为音乐 · Huawei Music')
];

export function catalog(known: string[]): AppChoice[] {
  const rows = new Map<string, AppChoice>();
  for (const item of common) rows.set(item.id, item);
  for (const id of known) {
    if (!rows.has(id)) rows.set(id, new AppChoice(id));
  }
  return Array.from(rows.values());
}

export function matching(rows: AppChoice[], query: string, selected: string[], selectedOnly: boolean): AppChoice[] {
  const key = query.trim().toLowerCase();
  const ids = new Set<string>(selected);
  return rows.filter((row: AppChoice) => (!selectedOnly || ids.has(row.id)) &&
    (row.title.toLowerCase().includes(key) || row.id.toLowerCase().includes(key)));
}

export function updateSelection(selected: string[], ids: string[], add: boolean, limit: number): string[] {
  const result = new Set<string>(selected);
  for (const id of ids) {
    if (add) result.add(id);
    else result.delete(id);
  }
  if (result.size > limit) throw new Error('Too many applications');
  return Array.from(result);
}
