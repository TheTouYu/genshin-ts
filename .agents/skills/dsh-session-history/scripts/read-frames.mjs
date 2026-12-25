// @status: active (2026-12-25; Node 24 fallback for concatenated DSH v4 frames)
import {readFileSync,statSync} from 'node:fs'
import {once} from 'node:events'
import {zstdDecompressSync} from 'node:zlib'
const file=process.argv[2]
if(statSync(file).size>150e6) throw Error('Install zstd for large sessions')
const data=readFileSync(file)
let offset=0
while(offset<data.length){
  const {buffer,engine}=zstdDecompressSync(data.subarray(offset),{info:true,maxOutputLength:64<<20})
  if(!engine.bytesWritten) throw Error('Empty zstd frame at '+offset)
  offset+=engine.bytesWritten
  if(!process.stdout.write(buffer)) await once(process.stdout,'drain')
}
