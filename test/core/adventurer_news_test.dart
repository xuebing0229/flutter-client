import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_app/core/changelog/adventurer_news.dart';

void main() {
  test('0.2.9 升级 0.2.10 仅显示本次内测见闻', () {
    final entries = newsBetweenBuilds(
      22, 23, catalog: internalAdventurerNewsCatalog,
    );
    expect(entries.single.title, '自定义背景同步修复');
    expect(entries.single.displayVersion, '0.2.10');
    expect(internalAdventurerNewsVersion(23), '0.2.10');
  });

  test('0.2.8 升级 0.2.9 仅显示本次内测见闻', () {
    final entries = newsBetweenBuilds(
      21, 22, catalog: internalAdventurerNewsCatalog,
    );
    expect(entries.single.title, '收入统计显示修复');
    expect(entries.single.displayVersion, '0.2.9');
    expect(internalAdventurerNewsVersion(22), '0.2.9');
  });

  test('0.2.7 升级 0.2.8 仅显示本次内测见闻', () {
    final entries = newsBetweenBuilds(
      20, 21, catalog: internalAdventurerNewsCatalog,
    );
    expect(entries.single.title, '背景透明度实时预览修复');
    expect(entries.single.displayVersion, '0.2.8');
    expect(internalAdventurerNewsVersion(21), '0.2.8');
  });

  test('0.2.6 升级 0.2.7 仅显示本次内测见闻', () {
    final entries = newsBetweenBuilds(
      19, 20, catalog: internalAdventurerNewsCatalog,
    );
    expect(entries.single.title, '背景裁剪与铺满屏幕');
    expect(entries.single.displayVersion, '0.2.7');
    expect(internalAdventurerNewsVersion(20), '0.2.7');
  });

  test('0.2.5 升级 0.2.6 仅显示新增内测见闻', () {
    final entries = newsBetweenBuilds(
      18, 19, catalog: internalAdventurerNewsCatalog,
    );
    expect(entries.map((entry) => entry.title), [
      '背景裁剪与显示优化',
      '冒险者新见闻精简',
    ]);
    expect(entries.every((entry) => entry.displayVersion == '0.2.6'), isTrue);
    expect(internalAdventurerNewsVersion(19), '0.2.6');
  });

  test('0.2.3 升级 0.2.4 仅显示本次内测见闻', () {
    final entries = newsBetweenBuilds(
      16, 17, catalog: internalAdventurerNewsCatalog,
    );
    expect(entries.map((entry) => entry.title), [
      '背景透明度与底色',
      '透明界面层次优化',
      '统计图配色优化',
      '同步与日常操作完善',
    ]);
    expect(entries.every((entry) => entry.displayVersion == '0.2.4'), isTrue);
    expect(internalAdventurerNewsVersion(17), '0.2.4');
    expect(newsBetweenBuilds(17, 17, catalog: internalAdventurerNewsCatalog), isEmpty);
  });


  test('0.2.2 升级 0.2.3 仅显示过渡更新见闻', () {
    final entries = newsBetweenBuilds(15, 16, catalog: internalAdventurerNewsCatalog);
    expect(entries.length, 2);
    expect(entries.every((entry) => entry.displayVersion == '0.2.3'), isTrue);
    expect(internalAdventurerNewsVersion(16), '0.2.3');
  });

  test('0.2.1 升级 0.2.2 仅显示新增内测见闻', () {
    final entries = newsBetweenBuilds(
      14, 15, catalog: internalAdventurerNewsCatalog,
    );
    expect(entries.map((entry) => entry.title).toList(), [
      '排单概况',
      '手机与电脑独立背景',
      '跨设备同步与备份完善',
      '网页版与客户端体验统一',
      '操作提示与稳定性优化',
    ]);
    expect(entries.every((entry) => entry.displayVersion == '0.2.2'), isTrue);
    expect(internalAdventurerNewsVersion(14), '0.2.1');
    expect(internalAdventurerNewsVersion(15), '0.2.2');
    expect(newsBetweenBuilds(11, 15, catalog: internalAdventurerNewsCatalog).length, 6);
    expect(newsBetweenBuilds(15, 15, catalog: internalAdventurerNewsCatalog), isEmpty);
  });

  const entries = <AdventurerNewsEntry>[
    AdventurerNewsEntry(introducedBuild: 110, title: '功能 B', description: 'B'),
    AdventurerNewsEntry(introducedBuild: 107, title: '功能 A', description: 'A'),
    AdventurerNewsEntry(introducedBuild: 110, title: '110 修复', description: 'C'),
    AdventurerNewsEntry(introducedBuild: 112, title: '未来功能', description: 'D'),
  ];

  test('105 直升 110：应看到 A + B 和本版修复', () {
    final picked = newsBetweenBuilds(105, 110, catalog: entries);
    expect(picked.map((e) => e.title).toList(), ['功能 A', '功能 B', '110 修复']);
  });

  test('107 升到 110：不重复提示已经读过的 A', () {
    final picked = newsBetweenBuilds(107, 110, catalog: entries);
    expect(picked.map((e) => e.title).toList(), ['功能 B', '110 修复']);
  });

  test('105 升 107：只显示 A', () {
    final picked = newsBetweenBuilds(105, 107, catalog: entries);
    expect(picked.map((e) => e.title).toList(), ['功能 A']);
  });

  test('同版本重启或者回退版本不会重新弹出', () {
    expect(newsBetweenBuilds(110, 110, catalog: entries), isEmpty);
    expect(newsBetweenBuilds(110, 107, catalog: entries), isEmpty);
  });

  test('不会将未来的见闻提前透露，也不会漏掉同版多条', () {
    final picked = newsBetweenBuilds(107, 110, catalog: entries);
    expect(picked.length, 2);
    expect(picked.every((e) => e.introducedBuild == 110), isTrue);
  });

  test('106 的截图导入与 107 的新见闻按版本累加', () {
    expect(newsBetweenBuilds(105, 106).single.title, '截图识别批量导入');
    expect(newsBetweenBuilds(106, 107).single.title, '冒险者新见闻');
    expect(newsBetweenBuilds(105, 107).length, 2);
  });

  test('124 包含本轮截图识别导入优化', () {
    final picked = newsBetweenBuilds(121, 124);
    expect(picked.map((e) => e.title), contains('截图识别导入优化'));
  });

  test('125 向 124 用户补充同步恢复见闻', () {
    final picked = newsBetweenBuilds(124, 125);
    expect(picked.map((e) => e.title), contains('设备同步恢复与前台自动连接'));
  });

  test('126 向 125 用户补充 Windows 桌宠见闻', () {
    final picked = newsBetweenBuilds(125, 126);
    expect(picked.map((e) => e.title).toList(), ['Windows 桌宠']);
  });

  test('127 向 126 用户补充专注计时见闻', () {
    final picked = newsBetweenBuilds(126, 127);
    expect(picked.map((e) => e.title).toList(), ['专注计时']);
  });

  test('129 向 128 用户补充桌宠与专注整合见闻', () {
    final picked = newsBetweenBuilds(128, 129);
    expect(picked.map((e) => e.title).toList(), ['桌宠与专注整合完善']);
  });

  test('130 向 129 用户补充桌宠布局与专注体验完善见闻', () {
    final picked = newsBetweenBuilds(129, 130);
    expect(picked.map((e) => e.title).toList(), ['桌宠布局与专注体验完善']);
  });

  test('131 向 130 用户补充桌宠定位与主题跟随修复见闻', () {
    final picked = newsBetweenBuilds(130, 131);
    expect(picked.map((e) => e.title).toList(), ['桌宠定位与主题跟随修复']);
  });

  test('132 向 131 用户补充竖排气泡排版修复见闻', () {
    final picked = newsBetweenBuilds(131, 132);
    expect(picked.map((e) => e.title).toList(), ['竖排气泡排版修复']);
  });

  test('133 向 132 用户补充本轮专注参考图与 Windows OCR 见闻', () {
    final picked = newsBetweenBuilds(132, 133);
    expect(
      picked.map((e) => e.title).toList(),
      ['专注、参考图与 Windows 截图识别升级'],
    );
  });

  test('135 包含内测前稳定性完善见闻', () {
    final picked = newsBetweenBuilds(134, 135);
    expect(picked.map((e) => e.title).toList(), ['内测前稳定性完善']);
  });

  test('142 包含本轮内测回归清理见闻', () {
    final picked = newsBetweenBuilds(141, 142);
    expect(picked.map((e) => e.title).toList(), ['内测回归继续清理']);
  });

  test('143 包含桌宠素材保护修复见闻', () {
    final picked = newsBetweenBuilds(142, 143);
    expect(picked.map((e) => e.title).toList(), ['桌宠素材保护修复']);
  });

  test('145 包含新设备加入状态修复见闻', () {
    final picked = newsBetweenBuilds(144, 145);
    expect(picked.map((e) => e.title).toList(), ['新设备加入状态修复']);
  });

  test('146 包含 UI 质感见闻', () {
    final picked = newsBetweenBuilds(145, 146);
    expect(picked.map((e) => e.title).toList(), ['UI 质感：毛玻璃与液态玻璃']);
  });

  test('147 包含 UI 质感重新打磨见闻', () {
    final picked = newsBetweenBuilds(146, 147);
    expect(picked.map((e) => e.title).toList(), ['UI 质感重新打磨']);
  });

  test('148 包含十二种 UI 风格见闻', () {
    final picked = newsBetweenBuilds(147, 148);
    expect(picked.map((e) => e.title).toList(), ['十二种 UI 风格']);
  });


  test('149 包含 UI 风格质感重做见闻', () {
    final picked = newsBetweenBuilds(148, 149);
    expect(picked.map((e) => e.title).toList(), ['UI 风格质感重做']);
  });


  test('150 包含 UI 风格明暗与组件统一修复见闻', () {
    final picked = newsBetweenBuilds(149, 150);
    expect(
      picked.map((e) => e.title).toList(),
      ['UI 风格明暗与组件统一修复'],
    );
  });

  test('182 包含电池优化设置修复见闻', () {
    final picked = newsBetweenBuilds(181, 182);
    expect(picked.map((e) => e.title).toList(), ['电池优化设置修复']);
  });

  test('183 包含网页版设备同步支持见闻', () {
    final picked = newsBetweenBuilds(182, 183);
    expect(picked.map((e) => e.title).toList(), ['网页版设备同步支持']);
  });

  test('191 包含重装后重新加入设备修复见闻', () {
    final picked = newsBetweenBuilds(190, 191);
    expect(picked.map((e) => e.title).toList(), ['重装后重新加入设备修复']);
  });

  test('192 包含新设备回应码显示修复见闻', () {
    final picked = newsBetweenBuilds(191, 192);
    expect(picked.map((e) => e.title).toList(), ['新设备回应码显示修复']);
  });

  test('193 包含电脑确认回应码卡死修复见闻', () {
    final picked = newsBetweenBuilds(192, 193);
    expect(picked.map((e) => e.title).toList(), ['电脑确认回应码卡死修复']);
  });

  test('195 包含卸载后重新加入设备修复见闻', () {
    final picked = newsBetweenBuilds(194, 195);
    expect(picked.map((e) => e.title).toList(), ['卸载后重新加入设备修复']);
  });

  test('196 包含临时账号目录卡死修复见闻', () {
    final picked = newsBetweenBuilds(195, 196);
    expect(picked.map((e) => e.title).toList(), ['临时账号目录卡死修复']);
  });

  test('197 包含 Windows 设备同步自愈见闻', () {
    final picked = newsBetweenBuilds(196, 197);
    expect(picked.map((e) => e.title).toList(), ['Windows 设备同步自愈']);
  });

  test('198 包含回应码确认前状态修复见闻', () {
    final picked = newsBetweenBuilds(197, 198);
    expect(picked.map((e) => e.title).toList(), ['回应码确认前状态修复']);
  });

  test('200 包含设备加入诊断版见闻', () {
    final picked = newsBetweenBuilds(199, 200);
    expect(picked.map((e) => e.title).toList(), ['设备加入诊断版']);
  });

  test('201 包含 Android 新设备加入后台切换修复见闻', () {
    final picked = newsBetweenBuilds(200, 201);
    expect(
      picked.map((e) => e.title).toList(),
      ['Android 新设备加入后台切换修复'],
    );
  });

  test('202 包含截图识别结构化回归修复见闻', () {
    final picked = newsBetweenBuilds(201, 202);
    expect(
      picked.map((e) => e.title).toList(),
      ['截图识别结构化回归修复'],
    );
  });

  test('203 包含截图导入类型误选保护见闻', () {
    final picked = newsBetweenBuilds(202, 203);
    expect(
      picked.map((e) => e.title).toList(),
      ['截图导入类型误选保护'],
    );
  });

  test('204 包含成品总概览与小票预设分享见闻', () {
    final picked = newsBetweenBuilds(203, 204);
    expect(
      picked.map((e) => e.title).toList(),
      ['成品总概览与小票预设分享'],
    );
  });

  test('211 包含快速上手引导与小票恢复完善见闻', () {
    final picked = newsBetweenBuilds(210, 211);
    expect(
      picked.map((e) => e.title).toList(),
      ['快速上手引导与小票恢复完善'],
    );
  });

  test('212 包含完整新手引导见闻', () {
    final picked = newsBetweenBuilds(211, 212);
    expect(
      picked.map((e) => e.title).toList(),
      ['完整新手引导'],
    );
  });

  test('213 包含新手引导高亮与网页版安装完善见闻', () {
    final picked = newsBetweenBuilds(212, 213);
    expect(
      picked.map((e) => e.title).toList(),
      ['新手引导高亮与网页版安装完善'],
    );
  });

  test('214 包含新手引导定位修正见闻', () {
    final picked = newsBetweenBuilds(213, 214);
    expect(
      picked.map((e) => e.title).toList(),
      ['新手引导定位修正'],
    );
  });

  test('215 包含新手引导直接操作见闻', () {
    final picked = newsBetweenBuilds(214, 215);
    expect(
      picked.map((e) => e.title).toList(),
      ['新手引导可以直接操作高亮控件'],
    );
  });

  test('219 包含新手引导下拉菜单遮挡修复见闻', () {
    final picked = newsBetweenBuilds(218, 219);
    expect(
      picked.map((e) => e.title).toList(),
      ['新手引导下拉菜单遮挡修复'],
    );
  });

  test('220 包含新手引导不遮挡高亮内容见闻', () {
    final picked = newsBetweenBuilds(219, 220);
    expect(
      picked.map((e) => e.title).toList(),
      ['新手引导不再遮挡高亮内容'],
    );
  });

  test('221 包含新手引导自动找到屏幕外目标见闻', () {
    final picked = newsBetweenBuilds(220, 221);
    expect(
      picked.map((e) => e.title).toList(),
      ['新手引导自动找到屏幕外目标'],
    );
  });

  test('222 包含电脑端新手引导定位修复见闻', () {
    final picked = newsBetweenBuilds(221, 222);
    expect(
      picked.map((e) => e.title).toList(),
      ['电脑端新手引导定位修复'],
    );
  });

  test('223 包含电脑端首次添加设备流程修复见闻', () {
    final picked = newsBetweenBuilds(222, 223);
    expect(
      picked.map((e) => e.title).toList(),
      ['电脑端首次添加设备流程修复'],
    );
  });

  test('224 包含手机端首次添加设备启动流程修复见闻', () {
    final picked = newsBetweenBuilds(223, 224);
    expect(
      picked.map((e) => e.title).toList(),
      ['手机端首次添加设备启动流程修复'],
    );
  });

  test('225 包含首次添加设备备用连接见闻', () {
    final picked = newsBetweenBuilds(224, 225);
    expect(
      picked.map((e) => e.title).toList(),
      ['首次添加设备增加备用连接'],
    );
  });
  test('230 包含三端一致性继续完善见闻', () {
    final picked = newsBetweenBuilds(229, 230);
    expect(
      picked.map((e) => e.title).toList(),
      ['手机、电脑与网页版一致性继续完善'],
    );
  });
  test('231 包含网页版更新缓存修复见闻', () {
    final picked = newsBetweenBuilds(230, 231);
    expect(
      picked.map((e) => e.title).toList(),
      ['网页版更新缓存修复'],
    );
  });


  test('232 包含网页版安装提示状态修复见闻', () {
    final picked = newsBetweenBuilds(231, 232);
    expect(
      picked.map((e) => e.title).toList(),
      ['网页版安装提示状态修复'],
    );
  });


  test('233 包含网页版旧缓存白屏修复见闻', () {
    final picked = newsBetweenBuilds(232, 233);
    expect(
      picked.map((e) => e.title).toList(),
      ['网页版旧缓存白屏修复'],
    );
  });


  test('234 包含安卓网页版白屏稳定性修复见闻', () {
    final picked = newsBetweenBuilds(233, 234);
    expect(
      picked.map((e) => e.title).toList(),
      ['安卓网页版白屏稳定性修复'],
    );
  });


  test('235 包含网页版更新启动链修复见闻', () {
    final picked = newsBetweenBuilds(234, 235);
    expect(
      picked.map((e) => e.title).toList(),
      ['网页版更新启动链修复'],
    );
  });


  test('236 包含网页版启动诊断完善见闻', () {
    final picked = newsBetweenBuilds(235, 236);
    expect(
      picked.map((e) => e.title).toList(),
      ['网页版启动诊断完善'],
    );
  });


  test('237 包含网页版流畅度与教程高亮修复见闻', () {
    final picked = newsBetweenBuilds(236, 237);
    expect(
      picked.map((e) => e.title).toList(),
      ['网页版流畅度与教程高亮修复'],
    );
  });


  test('238 包含网页版教程高亮挖洞修复见闻', () {
    final picked = newsBetweenBuilds(237, 238);
    expect(
      picked.map((e) => e.title).toList(),
      ['网页版教程高亮挖洞修复'],
    );
  });

  test('242–257 missed news is backfilled once on upgrade to 259', () {
    final picked = newsForUpgrade(257, 259);
    expect(picked.map((e) => e.introducedBuild),
        [242, 243, 244, 245, 246, 247, 248, 249, 250, 251, 252, 253, 255, 256, 257, 259]);
    expect(newsForUpgrade(259, 259), isEmpty);
    expect(newsForUpgrade(259, 260).single.introducedBuild, 260);
    expect(newsBetweenBuilds(257, 259).single.introducedBuild, 259);
  });

}
