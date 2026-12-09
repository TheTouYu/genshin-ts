import { readFileSync } from 'node:fs'
const j = JSON.parse(readFileSync('.scratch/t10c/disc.json', 'utf8'))
console.log('instances=' + j.instanceCount + ' templates=' + j.templateCount + ' sha=' + j.sourceSha256.slice(0, 16))
for (const t of j.templates || []) console.log('TEMPLATE', t.groupId, t.name)
for (const i of j.instances || []) {
  console.log('INST', JSON.stringify({ id: i.id, name: i.name, parentId: i.parentId, parent: i.parent,
    mounts: (i.mounts || []).map(m => ({ host: m.hostId, script: m.scriptGuids })) }))
}
