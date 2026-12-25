// @status: active (2026-12-25; verify creative text handoff without a browser)
import {test} from 'node:test'
import assert from 'node:assert/strict'
import {readFileSync} from 'node:fs'
import {customTask} from './brief.mjs'

const guide=readFileSync(new URL('../../../../frameworks/qxqy-ui/templates/one-line.md',import.meta.url),'utf8')
test('任务书保留动词与分工，原句独立，未混入例子或强制玩法',()=>{
  const original='做一款《风筝邮局》，两位玩家一位收线一位借风，穿过雨幕把信送到亮灯的窗口。'
  const task=customTask(original,guide)
  assert.equal(task.split(original).length,2)
  assert.match(task,/早按、晚按与松手/)
  assert.match(task,/交换分工再玩/)
  assert.match(task,/一局再扩充/)
  assert.doesNotMatch(task,/潮汐引灯|交换先后手再比|指定网络和设备|测试被挡后/)
  assert.match(task,/给制作代理的任务/)
})
test('不根据标题猜模式，记录多人要求和单人路线',()=>{
  const solo=customTask('做一款《网络对决》，单人跳跃挑战。',guide)
  assert.doesNotMatch(solo,/交换先后手再比|按指定网络和设备/)
  assert.match(solo,/独立开局/)
  const versus=customTask('同屏对决，也支持异机联机和中途观战。',guide)
  for(const term of ['触区','交换先后手','指定网络和设备','观战者能说出'])assert(versus.includes(term))
})
test('保留多行原句为缩进文本，空白、超长与缺少正文章节停止',()=>{
  const raw='点亮第一朵花\n# 花期\n\n<光路>'
  assert.equal(customTask(raw,guide).split('## 创意原文\n\n')[1].split('\n\n以上是创意资料')[0],
    '    点亮第一朵花\n    # 花期\n    \n    <光路>')
  for(const value of [' ','灯'.repeat(321),undefined])assert.throws(()=>customTask(value,guide))
  assert.throws(()=>customTask(raw,'# 旧文档'),/指引有变/)
})
