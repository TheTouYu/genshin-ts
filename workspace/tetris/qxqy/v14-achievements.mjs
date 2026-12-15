// Preserve the existing ordinary achievements. Hidden guide entries also consume slots.
import {readFileSync,writeFileSync} from 'node:fs'
import {readAchievements} from '../../../dist/src/cli/gil_achievements.js'
import assert from 'node:assert/strict'
const [original, spec, result] = process.argv.slice(2)
const source = readAchievements(readFileSync(original))
const {image,imageBytes,...extreme} = source.extreme
const {normal,flags} = source
assert(image?.length && flags.f6===1)
assert(normal.length<=5,`普通成就超限：${normal.length}/5（含隐藏项），停止生成；不自动删项`)
if (!result) writeFileSync(spec,JSON.stringify({normal,flags,extreme}),{flag:'wx'})
else {
  const back=readAchievements(readFileSync(result))
  assert.deepEqual(back,source)
  console.log('Achievements preserved:',normal.length,'normal, extreme icon bytes:',image.length,flags)
}
